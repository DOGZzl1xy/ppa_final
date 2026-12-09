# 02_clean_crashes.R
# Harmonises the four crash vintages into one table: one row per crash (CRN),
# 2013-2025, common column names, projected to EPSG:2272 (PA South, feet).
# Output: data/processed/crashes.rds (sf points)

suppressPackageStartupMessages({
  library(sf)
  library(dplyr)
  library(readr)
})

rd <- function(f) read_csv(file.path("data/raw", f), show_col_types = FALSE, guess_max = 50000)
num <- function(x) suppressWarnings(as.numeric(x))

# 2013-2017: coordinates come from the point geometry (text lat/lon is blank
# for 2013-2016)
a <- st_read("data/raw/crash_2013_2017.gpkg", quiet = TRUE)
xy <- st_coordinates(a)
a <- st_drop_geometry(a)
names(a) <- tolower(names(a))
a$lon <- xy[, 1]; a$lat <- xy[, 2]
a <- a %>% transmute(
  crn, year = crash_year, month = crash_month, dow = day_of_week, hour = num(hour_of_day),
  lat, lon,
  ped = pedestrian, bike = as.integer(bicycle_count > 0),
  speeding, speeding_related,
  ksi = fatal_or_maj_inj, fatal, injury = injury_or_fatal,
  ped_ksi = as.integer((ped_death_count + ped_maj_inj_count) > 0),
  intersection, signalized = signalized_int,
  vintage = "2013_2017_VZ"
)

b <- rd("crash_2018.csv.gz") %>% transmute(
  crn, year = crash_year, month = crash_mont, dow = day_of_wee, hour = num(hour_of_da),
  lat = dec_lat, lon = dec_long,
  ped = pedestrian, bike = bicycle,
  speeding, speeding_related = speeding_r,
  ksi = fatal_or_s, fatal, injury = injury_or_,
  ped_ksi = as.integer((ped_death_ + ped_susp_s) > 0),
  intersection = intersec_1, signalized,
  interstate,
  vintage = "2018_2022"
)

std <- function(x, lat, lon, vintage) x %>% transmute(
  crn, year = crash_year, month = crash_month, dow = day_of_week, hour = num(hour_of_day),
  lat = .data[[lat]], lon = .data[[lon]],
  ped = pedestrian, bike = bicycle,
  speeding, speeding_related,
  ksi = fatal_or_susp_serious_inj, fatal, injury = injury_or_fatal,
  ped_ksi = as.integer((ped_death_count + ped_susp_serious_inj_count) > 0),
  intersection, signalized = signalized_int,
  interstate,
  vintage = vintage
)
c1 <- std(rd("crash_2019_2020.csv.gz"), "dec_lat", "dec_long", "2019_2023")
d1 <- std(rd("crash_2021_2025.csv.gz"), "dec_latitude", "dec_longitude", "2021_2025")

# column types differ between vintages (e.g. month is text in newer files)
to_num <- function(x) x %>% mutate(across(-vintage, num))
crashes <- bind_rows(lapply(list(a, b, c1, d1), to_num)) %>%
  mutate(
    hour = ifelse(hour > 23, NA, hour),               # 99 = unknown
    weekday = dow %in% 2:6,                            # PennDOT: 1 = Sunday
    school_month = !month %in% c(7, 8)
  )

stopifnot(!any(duplicated(crashes$crn)))

n_all <- nrow(crashes)
crashes <- crashes %>%
  filter(!is.na(lat), !is.na(lon), lat > 39.8, lat < 40.2, lon > -75.4, lon < -74.9)
message(sprintf("dropped %d of %d crashes with missing / out-of-city coordinates", n_all - nrow(crashes), n_all))

crashes <- st_as_sf(crashes, coords = c("lon", "lat"), crs = 4326) %>% st_transform(2272)

dir.create("data/processed", recursive = TRUE, showWarnings = FALSE)
saveRDS(crashes, "data/processed/crashes.rds")

print(crashes %>% st_drop_geometry() %>% group_by(year) %>% summarise(
  n = n(), ped = sum(ped), bike = sum(bike), speeding_related = sum(speeding_related),
  ksi = sum(ksi), fatal = sum(fatal), hour_missing = sum(is.na(hour)),
  interstate = sum(interstate, na.rm = TRUE)
), n = 20)
