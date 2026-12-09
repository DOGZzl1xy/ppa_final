# Five annual review slots. Requires only committed data/processed inputs.
# Fit once on 2016-22. Update histories annually, exactly as in 07_model.R.
suppressPackageStartupMessages({library(dplyr); library(sf)})
source("scripts/_model_spec.R")
source("scripts/_selection.R")
dir.create("outputs/tables", recursive = TRUE, showWarnings = FALSE)
years <- 2023:2025
panel <- readRDS("data/processed/panel_street.rds") %>%
  mutate(yr = factor(pmin(year, min(years) - 1L)))
tr <- filter(panel, year %in% 2016:2022)
te <- fit_predict(tr, filter(panel, year %in% years))
te$school_model <- school_predict(tr, te)$p_score
te$drop_2020_21 <- fit_predict(filter(tr, !year %in% 2020:2021), te)$p_score
te <- te %>% mutate(
  history_school = score_of(s_ksish_lag5, s_pedsh_lag5, s_spdsh_lag5),
  history_all = score_of(s_ksi_lag5, s_ped_lag5, s_spd_lag5),
  forecast = p_score, actual_score = score_of(s_ksi, s_ped, s_spd),
  school_score = score_of(s_ksish, s_pedsh, s_spdsh))
conflicts <- street_conflicts(readRDS("data/processed/street_units.rds"))
methods <- c("forecast", "history_all", "history_school", "school_model", "drop_2020_21")
pick <- function(d, m, reverse = FALSE) {
  selected <- choose_sites(d, d[[m]], conflicts, 5L, reverse)
  stopifnot(nrow(selected) == 5L, !anyDuplicated(selected$campus_id))
  selected %>% transmute(year, method = m, position = row_number(), unit_id, campus_id,
    school = campus_name, street = stname, ranking_value = .data[[m]],
    actual_score, school_score, high = actual_score >= HIGH_RISK)
}
replay <- function(reverse) bind_rows(lapply(years, function(y) {
  d <- filter(te, year == y)
  bind_rows(lapply(methods, function(m) pick(d, m, reverse)))
}))
picks <- replay(FALSE)
reversed <- replay(TRUE)
summary_rows <- function(d) d %>% summarise(
  n = n(), hits = sum(high), precision = mean(high), mean_score = mean(actual_score),
  school_nonzero = sum(school_score > 0), mean_school_score = mean(school_score),
  hits_at_5 = sum(actual_score >= 5), hits_at_11 = sum(actual_score >= 11),
  .groups = "drop")
summarize_picks <- function(x) bind_rows(
  x %>% group_by(method, year) %>% summary_rows() %>% mutate(year = as.character(year)),
  x %>% group_by(method) %>% summary_rows() %>% mutate(year = "2023-2025")
) %>% arrange(method, year)
results <- summarize_picks(picks)
# Reversing ID precedence is a stress test, not a bound on all possible ties.
ties <- summarize_picks(reversed) %>% select(method, year, reverse_hits = hits,
  reverse_mean = mean_score, reverse_school_nonzero = school_nonzero,
  reverse_school_mean = mean_school_score)
results <- left_join(results, ties, by = c("method","year"))
write.csv(picks, "outputs/tables/top5_selected.csv", row.names = FALSE)
write.csv(results, "outputs/tables/top5_summary.csv", row.names = FALSE)
print(as.data.frame(filter(results, year == "2023-2025")))
