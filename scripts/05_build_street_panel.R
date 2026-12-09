# 05_build_street_panel.R
# The unit of analysis: campus x fronting street.
# One unit = one street that fronts a campus, followed out to 800 ft from the
# parcel in both directions (about the 1,600 ft legal maximum of a school zone).
# Output: data/processed/street_units.rds (sf), data/processed/panel_street.rds

suppressPackageStartupMessages({
  library(sf)
  library(dplyr)
  library(tidyr)
  library(readr)
})
sf_use_s2(FALSE)

FRONT_FT <- 100; ZONE_FT <- 800; CRASH_FT <- 50
years <- 2013:2025

z <- readRDS("data/processed/zones.rds")
campus <- z$campus
crashes <- readRDS("data/processed/crashes.rds")

cl <- st_read("data/raw/street_centerline.gpkg", quiet = TRUE) %>%
  st_transform(2272) %>% filter(class %in% 2:5) %>%
  select(seg_id, stname, class, responsibl)
spd <- read_csv("data/raw/speed_limits.csv.gz", show_col_types = FALSE) %>%
  transmute(seg_id, speed_30plus = speed_limit_range %in% c("30 - 35 MPH", "40 - 45 MPH", "50 MPH +")) %>%
  distinct(seg_id, .keep_all = TRUE)
cl <- left_join(cl, spd, by = "seg_id") %>% mutate(speed_30plus = coalesce(speed_30plus, FALSE))

front <- z$front   # fronting streets per campus, from 03_build_school_zones.R

segs <- st_join(cl, z$buf800["campus_id"], join = st_intersects, left = FALSE) %>%
  inner_join(front, by = c("campus_id", "stname"))
segs <- suppressWarnings(st_intersection(segs, z$buf800 %>% select(cid = campus_id))) %>%
  filter(campus_id == cid) %>% select(-cid)
segs$len_ft <- as.numeric(st_length(segs))

units <- segs %>%
  group_by(campus_id, stname) %>%
  summarise(
    street_ft    = sum(len_ft),
    street_class = min(class),                               # 2 = major arterial ... 5 = local
    speed30      = sum(len_ft[speed_30plus]) / sum(len_ft) >= 0.5,
    state_road   = sum(len_ft[responsibl == "STATE"]) / sum(len_ft) >= 0.5,
    .groups = "drop"
  ) %>%
  mutate(unit_id = row_number(), arterial = street_class %in% 2:3)

uzone <- st_buffer(units, CRASH_FT)
sig <- st_read("data/raw/signals.gpkg", quiet = TRUE) %>% st_transform(2272)
units$n_signals <- lengths(st_intersects(uzone, sig))

# ---- existing / approved corridor speed cameras (ASE) ----------------------
ase <- st_read("data/raw/ase_school_lines.gpkg", quiet = TRUE) %>% st_transform(2272)
ase_share <- function(status) {
  # 150 ft: wide boulevards (Roosevelt Blvd) have several parallel centerlines
  a <- st_union(st_buffer(ase[ase$Status == status, ], 150))
  hit <- suppressWarnings(st_intersection(units["unit_id"], a))
  len <- tapply(as.numeric(st_length(hit)), hit$unit_id, sum)
  coalesce(as.numeric(len[as.character(units$unit_id)]), 0) / units$street_ft
}
units$ase_existing_share <- ase_share("Existing")
units$ase_approved <- ase_share("Approved") >= 0.5
# Label only - these streets stay in the model and in the evaluation. A unit is
# labelled when most of it (>= 50%) lies inside a corridor the city's layer
# (October 2025) marks "Existing". Corridor cameras sit on arterials, so local
# streets that merely run alongside a corridor (e.g. Saint Marks St) are not labelled.
units$ase_existing <- units$ase_existing_share >= 0.5 & units$street_class %in% 2:3

# ---- SEPTA bus stops (Fall 2019 weekday boardings + alightings) -------------
bus <- st_read("data/raw/septa_bus_2019.gpkg", quiet = TRUE) %>% st_transform(2272) %>%
  group_by(Stop_Code) %>% summarise(act = sum(WKDY_ONS + WKDY_OFFS, na.rm = TRUE), .groups = "drop")
bj <- st_join(bus, st_buffer(units["unit_id"], 100), join = st_within, left = FALSE) %>% st_drop_geometry() %>%
  group_by(unit_id) %>% summarise(n_bus_stops = n(), bus_activity = sum(act), .groups = "drop")
units <- left_join(units, bj, by = "unit_id") %>%
  mutate(n_bus_stops = coalesce(n_bus_stops, 0L), bus_activity = coalesce(bus_activity, 0))

# crash counts per unit-year (sh = weekday 7:00-15:59 in school months)
crashes <- crashes %>% mutate(sh = weekday & school_month & !is.na(hour) & hour >= 7 & hour <= 15)
j <- st_join(crashes, uzone["unit_id"], join = st_within, left = FALSE) %>% st_drop_geometry()
cnt <- j %>%
  group_by(unit_id, year) %>%
  summarise(s_all = n(), s_ped = sum(ped == 1), s_spd = sum(speeding_related == 1),
            s_ksi = sum(ksi == 1),
            s_allsh = sum(sh), s_pedsh = sum(ped == 1 & sh), s_spdsh = sum(speeding_related == 1 & sh),
            s_ksish = sum(ksi == 1 & sh), .groups = "drop") %>%
  complete(unit_id = units$unit_id, year = years) %>%
  mutate(across(starts_with("s_"), ~ coalesce(.x, 0L)))

lagv <- c("s_all", "s_ped", "s_spd", "s_ksi", "s_allsh", "s_pedsh", "s_spdsh", "s_ksish")
cnt <- cnt %>% arrange(unit_id, year) %>% group_by(unit_id) %>%
  mutate(across(all_of(lagv), list(lag1 = ~ lag(.x, 1),
                                   lag3 = ~ lag(.x, 1) + lag(.x, 2) + lag(.x, 3),
                                   lag5 = ~ lag(.x, 1) + lag(.x, 2) + lag(.x, 3) + lag(.x, 4) + lag(.x, 5)),
                .names = "{.col}_{.fn}")) %>% ungroup()

# campus-level context: whole-campus corridor history and the 800-1,600 ft ring
cp <- readRDS("data/processed/panel.rds") %>%
  select(campus_id, year, z_all_lag3, z_ped_lag3, z_spd_lag3, z_ksi_lag3,
         r_ped_lag3, r_spd_lag3, r_ksi_lag3, council, neighborhood, campus_name)

panel <- cnt %>%
  inner_join(st_drop_geometry(units), by = "unit_id") %>%
  inner_join(cp, by = c("campus_id", "year"))

saveRDS(units, "data/processed/street_units.rds")
saveRDS(panel, "data/processed/panel_street.rds")

cat("street units:", nrow(units), " campuses:", n_distinct(units$campus_id), "\n")
cat("street length (ft):\n"); print(round(quantile(units$street_ft, c(0, .1, .25, .5, .75, .9, 1))))
cat("class:\n"); print(table(units$street_class)); cat("speed30:", mean(units$speed30), " state:", mean(units$state_road), "\n")
q <- panel %>% filter(year >= 2019)
for (v in lagv) cat(sprintf("%-6s mean %.2f  zero %.0f%%  var/mean %.2f\n", v, mean(q[[v]]), 100 * mean(q[[v]] == 0), var(q[[v]]) / mean(q[[v]])))
