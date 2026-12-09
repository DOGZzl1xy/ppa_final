# 06_unit_attributes.R
# Attributes used to break results down (not used as model predictors):
#   school_type  - district (by level) / charter / private-parochial
#   income_group - tercile of tract median household income (ACS 5-year)
#   pilot        - one of the 7 school zones the city permitted in March 2025
# Output: data/processed/unit_attributes.rds  (one row per street unit)

suppressPackageStartupMessages({
  library(sf)
  library(dplyr)
  library(tidycensus)
})
sf_use_s2(FALSE)

units  <- readRDS("data/processed/street_units.rds")
campus <- readRDS("data/processed/zones.rds")$campus

# ---- school type -------------------------------------------------------------
# District schools are split into K-8 and high school; charter and private /
# parochial are separate. Widener Memorial (a district school for students with
# disabilities, and one of the city's pilot sites) is kept as its own category.
# Contracted alternative programmes are counted as district schools by grade.
schools <- st_read("data/raw/schools_parcels.gpkg", quiet = TRUE) %>% st_transform(2272) %>% st_make_valid()
schools <- schools %>%
  filter(!grade_level %in% "PRE-K/KINDERGARTEN", !grepl("VIRTUAL", school_name), !is.na(type_specific)) %>%
  mutate(cat = case_when(
    grepl("WIDENER MEMORIAL", school_name) ~ "District special education (Widener)",
    type_specific == "CHARTER" ~ "Charter",
    type_specific %in% c("ARCHDIOCESE", "PRIVATE") ~ "Private / parochial",
    grade_level %in% c("HIGH SCHOOL", "MIDDLE/HIGH") ~ "District high",
    TRUE ~ "District K-8"        # elementary, K-8, middle, and the few K-12 / ungraded programmes
  ))
# a campus with several schools takes the first category present in this order
ord  <- c("District special education (Widener)", "District high", "District K-8", "Charter", "Private / parochial")
key  <- st_as_text(st_geometry(schools))
ckey <- st_as_text(st_geometry(campus))
campus$school_type <- vapply(ckey, function(k) ord[min(match(schools$cat[key == k], ord))], character(1))
campus$n_types     <- vapply(ckey, function(k) length(unique(schools$cat[key == k])), integer(1))

# ---- ACS: median household income by tract -----------------------------------
acs <- get_acs(geography = "tract", state = "PA", county = "Philadelphia",
               variables = c(med_income = "B19013_001", pop = "B01003_001",
                             hh = "B08201_001", hh_nocar = "B08201_002",
                             pov_den = "B17001_001", pov = "B17001_002",
                             white_nh = "B03002_003", black_nh = "B03002_004", hisp = "B03002_012"),
               year = 2023, survey = "acs5", output = "wide", geometry = TRUE, progress_bar = FALSE) %>%
  st_transform(2272) %>%
  transmute(GEOID, med_income = med_incomeE, med_income_moe = med_incomeM, pop = popE,
            pct_nocar = hh_nocarE / hhE, pct_poverty = povE / pov_denE,
            pct_black = black_nhE / popE, pct_hisp = hispE / popE, pct_white = white_nhE / popE)

cen <- suppressWarnings(st_point_on_surface(campus["campus_id"]))
ca  <- st_join(cen, acs) %>% st_drop_geometry()

# campuses whose own tract has no income estimate take the nearest tract that has one
miss <- is.na(ca$med_income)
if (any(miss)) {
  ok <- acs[!is.na(acs$med_income), ]
  ca[miss, names(st_drop_geometry(ok))] <- st_drop_geometry(ok)[st_nearest_feature(cen[miss, ], ok), ]
  message("campuses using nearest tract for income: ", sum(miss))
}

# terciles are cut across all Philadelphia tracts, so the three groups hold equal
# numbers of tracts but unequal numbers of schools
cuts <- quantile(acs$med_income, c(1/3, 2/3), na.rm = TRUE)
ca$income_group <- cut(ca$med_income, c(-Inf, cuts, Inf), labels = c("Low income", "Middle income", "High income"))
# ACS estimates come from a sample: flag campuses whose 90% margin of error straddles a cut point
lo <- ca$med_income - ca$med_income_moe
hi <- ca$med_income + ca$med_income_moe
ca$income_uncertain <- (lo < cuts[1] & hi > cuts[1]) | (lo < cuts[2] & hi > cuts[2])
message(sprintf("income cut points: $%s and $%s", format(round(cuts[1]), big.mark = ","), format(round(cuts[2]), big.mark = ",")))

# ---- the city's 7 permitted school zones (school + designated street) -------
pilot <- tibble::tribble(
  ~pat,                        ~street,
  "VISITATION",                "LEHIGH",
  "STETSON",                   "ALLEGHENY",
  "KIPP NORTH PHILADELPHIA",   "16TH",
  "WIDENER MEMORIAL",          "OLNEY",
  "NORTHEAST HIGH",            "COTTMAN",
  "HIGH SCHOOL OF THE FUTURE", "GIRARD",
  "SAYRE",                     "WALNUT"
)

attr <- st_drop_geometry(units) %>%
  select(unit_id, campus_id, stname, ase_existing, ase_approved) %>%
  left_join(st_drop_geometry(campus) %>% select(campus_id, campus_name, school_type, n_types, council, neighborhood), by = "campus_id") %>%
  left_join(ca, by = "campus_id")
attr$pilot <- FALSE
for (i in seq_len(nrow(pilot))) {
  attr$pilot <- attr$pilot | (grepl(pilot$pat[i], attr$campus_name) & grepl(pilot$street[i], attr$stname))
}

saveRDS(attr, "data/processed/unit_attributes.rds")

cat("pilot units matched:", sum(attr$pilot), "\n")
print(as.data.frame(attr[attr$pilot, c("campus_name", "stname", "school_type", "income_group", "med_income", "med_income_moe")]))
u1 <- attr[!duplicated(attr$campus_id), ]
cat("\ncampuses by school type x income group:\n")
print(addmargins(table(u1$school_type, u1$income_group)))
cat("campuses with more than one school category on the parcel:", sum(u1$n_types > 1), "\n")
cat("campuses whose income group is uncertain (margin of error crosses a cut point):",
    sum(u1$income_uncertain, na.rm = TRUE), "of", nrow(u1), "\n")
cat("median margin of error as % of the estimate:", round(100 * median(u1$med_income_moe / u1$med_income, na.rm = TRUE)), "%\n")
