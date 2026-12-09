# 08_rank_2026.R
# The product: a ranking of school-zone streets by predicted 2026 crash score.
# The model is refitted on every available target year (2016-2025) and predicts
# 2026 from 2023-2025 history.
# Two files are written:
#   outputs/ranking_2026_all_streets.csv - every street unit, ranked
#   outputs/ranking_2026_shortlist.csv   - de-duplicated list for the 5 seats:
#       one street per campus, and no two overlapping zones on the same street
# Streets that already have corridor speed cameras, streets on approved
# corridors and the city's 7 pilot zones stay in the ranking and are labelled.

suppressPackageStartupMessages({
  library(dplyr)
  library(sf)
})
source("scripts/_model_spec.R")
dir.create("outputs", showWarnings = FALSE)

FORECAST_YEAR <- 2026
units <- readRDS("data/processed/street_units.rds")
attrs <- readRDS("data/processed/unit_attributes.rds")
panel <- readRDS("data/processed/panel_street.rds")
campus_panel <- readRDS("data/processed/panel.rds")

last3 <- (FORECAST_YEAR - 3):(FORECAST_YEAR - 1)
stopifnot(all(last3 %in% panel$year))

# ---- predictor rows for the forecast year: lags built from the last 3 observed years
street_hist <- panel %>% filter(year %in% last3) %>% group_by(unit_id) %>%
  summarise(s_all_lag3 = sum(s_all), s_ped_lag3 = sum(s_ped), s_spd_lag3 = sum(s_spd), s_ksi_lag3 = sum(s_ksi),
            s_ped_lag1 = s_ped[year == max(last3)], s_spd_lag1 = s_spd[year == max(last3)],
            s_ksi_lag1 = s_ksi[year == max(last3)], .groups = "drop")
campus_hist <- campus_panel %>% filter(year %in% last3) %>% group_by(campus_id) %>%
  summarise(z_ped_lag3 = sum(z_ped), z_spd_lag3 = sum(z_spd), z_ksi_lag3 = sum(z_ksi),
            r_ped_lag3 = sum(r_ped), r_spd_lag3 = sum(r_spd), r_ksi_lag3 = sum(r_ksi), .groups = "drop")

train <- panel %>% filter(year >= 2016) %>% mutate(yr = factor(year))
new <- st_drop_geometry(units) %>%
  select(unit_id, campus_id, stname, street_ft, street_class, speed30, n_signals, bus_activity) %>%
  inner_join(street_hist, by = "unit_id") %>%
  inner_join(campus_hist, by = "campus_id") %>%
  mutate(yr = factor(max(train$year), levels = levels(train$yr)))   # no 2026 effect exists yet: reuse the latest year

pred <- fit_predict(train, new)

ranking <- pred %>%
  left_join(attrs %>% select(unit_id, campus_name, school_type, income_group, income_uncertain, med_income,
                             council, neighborhood, pilot, ase_existing, ase_approved), by = "unit_id") %>%
  arrange(desc(p_score)) %>%
  transmute(
    rank = row_number(), unit_id, campus_id,
    school = campus_name, street = stname,
    predicted_score = round(p_score, 2),
    expected_ped_crashes = round(p_ped, 2), expected_speeding_crashes = round(p_spd, 2), expected_ksi_crashes = round(p_ksi, 2),
    ped_crashes_last3yr = s_ped_lag3, speeding_crashes_last3yr = s_spd_lag3, ksi_crashes_last3yr = s_ksi_lag3,
    street_length_ft = round(street_ft), street_class,
    school_type, income_group, income_group_uncertain = income_uncertain, tract_median_income = med_income,
    council_district = council, neighborhood,
    city_pilot_zone = pilot, corridor_cameras_existing = ase_existing, corridor_cameras_approved = ase_approved
  )

# ---- shortlist: one street per campus; no overlapping zones on the same street
zone <- st_buffer(units, 50)
keep <- integer(0)
for (i in seq_len(nrow(ranking))) {
  id <- ranking$unit_id[i]
  if (ranking$campus_id[i] %in% ranking$campus_id[match(keep, ranking$unit_id)]) next
  same_street <- keep[ranking$street[match(keep, ranking$unit_id)] == ranking$street[i]]
  if (length(same_street) > 0 &&
      any(st_intersects(zone[zone$unit_id == id, ], zone[zone$unit_id %in% same_street, ], sparse = FALSE))) next
  keep <- c(keep, id)
}
shortlist <- ranking %>% filter(unit_id %in% keep) %>% mutate(shortlist_rank = row_number()) %>%
  relocate(shortlist_rank, .before = rank) %>% rename(rank_all_streets = rank)

write.csv(ranking,   "outputs/ranking_2026_all_streets.csv", row.names = FALSE)
write.csv(shortlist, "outputs/ranking_2026_shortlist.csv",   row.names = FALSE)
saveRDS(list(ranking = ranking, shortlist = shortlist), "data/processed/ranking_2026.rds")

cat("street units ranked:", nrow(ranking), " | shortlist after de-duplication:", nrow(shortlist), "\n\nTop 15 of the shortlist:\n")
print(as.data.frame(shortlist %>% head(15) %>%
  transmute(shortlist_rank, school = substr(school, 1, 34), street, score = predicted_score,
            ped = expected_ped_crashes, spd = expected_speeding_crashes, ksi = expected_ksi_crashes,
            type = school_type, income = income_group, pilot = city_pilot_zone,
            cam_existing = corridor_cameras_existing, cam_approved = corridor_cameras_approved)))
