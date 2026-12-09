# 04_build_campus_panel.R
# Builds the modelling table: one row per campus x year (2013-2025).
# Crash counts are taken in three areas (zone, buf800, ring) and then turned
# into lagged predictors. A predictor for year t only uses years < t.
# Output: data/processed/panel.rds

suppressPackageStartupMessages({
  library(sf)
  library(dplyr)
  library(tidyr)
})
sf_use_s2(FALSE)

crashes <- readRDS("data/processed/crashes.rds")
z <- readRDS("data/processed/zones.rds")
years <- 2013:2025

# school hours as defined in the city memo (weekday, 7:00-15:59), school months only
crashes <- crashes %>%
  mutate(sh = weekday & school_month & !is.na(hour) & hour >= 7 & hour <= 15)

count_in <- function(area, prefix) {
  j <- st_join(crashes, area["campus_id"], join = st_within, left = FALSE) %>% st_drop_geometry()
  out <- j %>%
    group_by(campus_id, year) %>%
    summarise(
      n_all = n(),
      n_ped = sum(ped == 1),
      n_spd = sum(speeding_related == 1),
      n_ksi = sum(ksi == 1),
      n_inj = sum(injury == 1),
      n_all_sh = sum(sh),
      n_ped_sh = sum(ped == 1 & sh),
      n_spd_sh = sum(speeding_related == 1 & sh),
      n_ksi_sh = sum(ksi == 1 & sh),
      .groups = "drop"
    ) %>%
    complete(campus_id = area$campus_id, year = years) %>%
    mutate(across(starts_with("n_"), ~ coalesce(.x, 0L)))
  names(out) <- sub("^n_", paste0(prefix, "_"), names(out))
  out
}

panel <- count_in(z$zone, "z") %>%
  full_join(count_in(z$buf800, "b"), by = c("campus_id", "year")) %>%
  full_join(count_in(z$ring, "r") %>% select(campus_id, year, r_all, r_ped, r_spd, r_ksi), by = c("campus_id", "year"))

# lagged predictors: previous year, and the sum of the previous three years
lag_vars <- setdiff(names(panel), c("campus_id", "year"))
panel <- panel %>%
  arrange(campus_id, year) %>%
  group_by(campus_id) %>%
  mutate(across(all_of(lag_vars),
                list(lag1 = ~ lag(.x, 1),
                     lag3 = ~ lag(.x, 1) + lag(.x, 2) + lag(.x, 3)),
                .names = "{.col}_{.fn}")) %>%
  ungroup()

panel <- panel %>%
  inner_join(st_drop_geometry(z$campus), by = "campus_id") %>%
  filter(!is.na(corridor_ft))

saveRDS(panel, "data/processed/panel.rds")
message(sprintf("panel: %d rows, %d campuses, %d years; rows with full 3-year lags: %d",
                nrow(panel), n_distinct(panel$campus_id), n_distinct(panel$year), sum(!is.na(panel$z_all_lag3))))
