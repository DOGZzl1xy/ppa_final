# 08_rank_2026.R
# The product: a ranking of school-zone streets by predicted 2026 school-hour score,
# plus camera candidates that rank high on both the forecast and the five-year count.
# The model is refitted on every available target year (2016-2025) and predicts
# 2026 from 2023-2025 history.
# Main ranking files:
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
source("scripts/_selection.R")
dir.create("outputs/tables", recursive = TRUE, showWarnings = FALSE)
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
  summarise(s_all_lag3 = sum(s_all),
            across(c(s_pedsh, s_spdsh, s_ksish, s_ped, s_spd, s_ksi),
                   list(lag3 = ~sum(.x), lag1 = ~.x[year == max(last3)]),
                   .names = "{.col}_{.fn}"), .groups = "drop")
campus_hist <- campus_panel %>% filter(year %in% last3) %>% group_by(campus_id) %>%
  summarise(z_ped_lag3 = sum(z_ped), z_spd_lag3 = sum(z_spd), z_ksi_lag3 = sum(z_ksi),
            r_ped_lag3 = sum(r_ped), r_spd_lag3 = sum(r_spd), r_ksi_lag3 = sum(r_ksi), .groups = "drop")

train <- panel %>% filter(year >= 2016, year < FORECAST_YEAR) %>% mutate(yr = factor(year))
new <- st_drop_geometry(units) %>%
  select(unit_id, campus_id, stname, street_ft, street_class, speed30, n_signals, bus_activity) %>%
  inner_join(street_hist, by = "unit_id") %>%
  inner_join(campus_hist, by = "campus_id") %>%
  mutate(yr = factor(max(train$year), levels = levels(train$yr)))   # no 2026 effect exists yet: reuse the latest year

# Policy weights enter only after prediction, never in model validation.
prioritize <- function(d) mutate(d, p_score = 5 * p_ksi + 3 * p_ped + p_spd)
pred <- prioritize(fit_predict(train, new))
full <- prioritize(fit_predict(train, new, window = "all"))

# The city's own measure on our streets: five years of school-hour crashes, 5/3/1.
hist5 <- panel %>% filter(year %in% (FORECAST_YEAR - 5):(FORECAST_YEAR - 1)) %>% group_by(unit_id) %>%
  summarise(history = weighted(sum(s_ksish), sum(s_pedsh), sum(s_spdsh)), .groups = "drop")
pred <- pred %>% left_join(hist5, by = "unit_id") %>%
  mutate(history = coalesce(history, 0), both = both_high(p_score, history))

ranking <- pred %>%
  left_join(attrs %>% select(unit_id, campus_name, school_type, income_group, income_uncertain, med_income,
                             council, neighborhood, pilot, ase_existing, ase_approved), by = "unit_id") %>%
  arrange(desc(p_score), unit_id) %>%
  transmute(
    rank = row_number(), unit_id, campus_id, target_window = "school_hours",
    school = campus_name, street = stname,
    predicted_score = round(p_score, 2),
    expected_ped_crashes = round(p_ped, 2), expected_speeding_crashes = round(p_spd, 2), expected_ksi_crashes = round(p_ksi, 2),
    five_year_history_score = history, both_high_percentile = round(both, 3),
    ped_crashes_last3yr = s_pedsh_lag3, speeding_crashes_last3yr = s_spdsh_lag3, ksi_crashes_last3yr = s_ksish_lag3,
    street_length_ft = round(street_ft), street_class,
    school_type, income_group, income_group_uncertain = income_uncertain, tract_median_income = med_income,
    council_district = council, neighborhood,
    city_pilot_zone = pilot, corridor_cameras_existing = ase_existing, corridor_cameras_approved = ase_approved
  )

# ---- Re-score all units before de-duplication. Density is a diagnostic:
# the total centerline length can include parallel carriageways.
scenarios <- list(
  main = pred$p_score,
  all_hours = full$p_score,
  equal = pred$p_ksi + pred$p_ped + pred$p_spd,
  severity = 10 * pred$p_ksi + 3 * pred$p_ped + pred$p_spd,
  speeding = 5 * pred$p_ksi + 3 * pred$p_ped + 3 * pred$p_spd,
  per_1000ft = 1000 * pred$p_score / pred$street_ft,
  history = pred$history,
  both_high = pred$both
)
stopifnot(all(pred$street_ft > 0))
# ---- shortlist: one street per campus; no overlapping zones on the same street
conflicts <- street_conflicts(units)
raw_score <- pred$p_score[match(ranking$unit_id, pred$unit_id)]
shortlist <- choose_sites(ranking, raw_score, conflicts) %>% mutate(shortlist_rank = row_number()) %>%
  relocate(shortlist_rank, .before = rank) %>% rename(rank_all_streets = rank)

# Preserve full-precision all-hours rankings for comparison on the same geometry.
comparison <- full %>% left_join(attrs %>% select(unit_id, campus_name), by = "unit_id") %>%
  transmute(unit_id, campus_id, school = campus_name, street = stname,
            all_hours_score = p_score, school_hours_score = pred$p_score,
            school_rank = match(unit_id, shortlist$unit_id))
all_list <- choose_sites(comparison, comparison$all_hours_score, conflicts)
comparison$all_hours_rank <- match(comparison$unit_id, all_list$unit_id)
write.csv(arrange(comparison, school_rank, unit_id), "outputs/tables/forecast_windows.csv", row.names = FALSE)

variants <- bind_rows(lapply(names(scenarios), function(key) {
  v <- scenarios[[key]][match(ranking$unit_id, pred$unit_id)]
  choose_sites(mutate(ranking, scenario_value = v), v, conflicts, k = 20) %>%
    transmute(scenario = key, position = row_number(), unit_id, campus_id, school, street,
              scenario_value, street_length_ft, main_rank = match(unit_id, shortlist$unit_id))
}))
overlap <- bind_rows(lapply(c(5L, 10L, 20L), function(k) {
  variants %>% filter(position <= k) %>% group_by(scenario) %>%
    summarise(top_k = k, shared_streets = sum(unit_id %in% head(shortlist$unit_id, k)),
              shared_campuses = sum(campus_id %in% head(shortlist$campus_id, k)), .groups = "drop")
}))
stopifnot(identical(variants$unit_id[1:20], head(shortlist$unit_id, 20)))
write.csv(variants, "outputs/tables/forecast_scenarios.csv", row.names = FALSE)
write.csv(overlap, "outputs/tables/forecast_overlap.csv", row.names = FALSE)

write.csv(ranking,   "outputs/ranking_2026_all_streets.csv", row.names = FALSE)
write.csv(shortlist, "outputs/ranking_2026_shortlist.csv",   row.names = FALSE)

# ---- camera candidates: streets high on both lists, with and without the
# corridors that already have speed cameras (October 2025 map layer)
cams <- bind_rows(lapply(c(all_streets = FALSE, skip_existing_cameras = TRUE), function(skip) {
  d <- if (skip) filter(ranking, !corridor_cameras_existing) else ranking
  choose_sites(d, pred$both[match(d$unit_id, pred$unit_id)], conflicts, k = 10) %>% mutate(position = row_number())
}), .id = "list") %>%
  mutate(review_rank = match(unit_id, shortlist$unit_id),
         history_rank = match(unit_id, ranking$unit_id[order(-ranking$five_year_history_score, ranking$rank)])) %>%
  transmute(list, position, unit_id, campus_id, school, street, both_high_percentile, review_rank, history_rank,
            predicted_score, five_year_history_score, school_type, income_group, council_district,
            city_pilot_zone, corridor_cameras_existing)
write.csv(cams, "outputs/camera_candidates_2026.csv", row.names = FALSE)
saveRDS(list(ranking = ranking, shortlist = shortlist, cameras = cams), "data/processed/ranking_2026.rds")
cat("\nCamera candidates (high on both lists):\n")
print(as.data.frame(cams %>% filter(position <= 5) %>% transmute(list, position, school = substr(school, 1, 30), street,
  review_rank, history_rank, cam = corridor_cameras_existing)))

cat("street units ranked:", nrow(ranking), " | shortlist after de-duplication:", nrow(shortlist), "\n\nTop 15 of the shortlist:\n")
print(as.data.frame(shortlist %>% head(15) %>%
  transmute(shortlist_rank, school = substr(school, 1, 34), street, score = predicted_score,
            ped = expected_ped_crashes, spd = expected_speeding_crashes, ksi = expected_ksi_crashes,
            type = school_type, income = income_group, pilot = city_pilot_zone,
            cam_existing = corridor_cameras_existing, cam_approved = corridor_cameras_approved)))
