# Check the rankings and validation tables after either build.
suppressPackageStartupMessages({library(sf); library(dplyr)})
source("scripts/_selection.R")
get_table <- function(name) read.csv(file.path("outputs", "tables", paste0(name, ".csv")))
v <- get_table("forecast_scenarios")
o <- get_table("forecast_overlap")
all_units <- read.csv("outputs/ranking_2026_all_streets.csv")
short <- read.csv("outputs/ranking_2026_shortlist.csv")
stopifnot(nrow(v) == 160, nrow(o) == 24,
          identical(head(short$unit_id,20), v$unit_id[v$scenario=="main"]),
          !anyDuplicated(short$campus_id), !anyDuplicated(all_units$unit_id),
          identical(short$unit_id, all_units$unit_id[short$rank_all_streets]))
conflicts <- street_conflicts(readRDS("data/processed/street_units.rds"))
check_sites <- function(x, k) {
  stopifnot(nrow(x)==k, !anyDuplicated(x$campus_id), all(x$unit_id %in% all_units$unit_id))
  for (id in x$unit_id) stopifnot(sum(x$unit_id %in% conflicts[[as.character(id)]])==1)
}
check_sites(short,nrow(short))
for (x in split(v, v$scenario)) check_sites(x,20)
for (i in seq_len(nrow(o))) {
  k <- o$top_k[i]
  a <- v[v$scenario == o$scenario[i] & v$position <= k, ]
  stopifnot(nrow(a) == k,
            sum(a$unit_id %in% head(short$unit_id, k)) == o$shared_streets[i],
            sum(a$campus_id %in% head(short$campus_id, k)) == o$shared_campuses[i])
}
source("scripts/_model_spec.R")
r <- readRDS("data/processed/model_results.rds")
d <- r$test
acc <- get_table("accuracy_by_outcome")
cm <- get_table("confusion_by_outcome")
cv <- get_table("spatial_cv_by_council_district")
variants <- get_table("models_tried")
annual <- get_table("annual_validation")
equity <- get_table("equity_errors_by_group")
panel <- readRDS("data/processed/panel_street.rds")
stopifnot(r$target == "school_hours", all(all_units$target_window == r$target),
          nrow(d) == 3L * 3L * nrow(all_units), !anyDuplicated(d[c("unit_id","year","outcome")]),
          setequal(d$year, 2023:2025), setequal(acc$outcome, OUTCOMES), nrow(acc) == 3,
          nrow(cm) == 6, nrow(annual) == 18, nrow(cv) == 30, nrow(r$moran) == 3,
          !any(grepl("score|city_like|back5", names(d))))
same <- function(x,y) isTRUE(all.equal(as.numeric(x),as.numeric(y),tolerance=1e-9))
for (o_id in OUTCOMES) {
  vars <- all.vars(formula(r$models[[o_id]]))
  stopifnot(all(c(paste0("s_", o_id, "sh", c("", "_lag1", "_lag3")), "s_all_lag3",
                  paste0(c("z_", "r_"), o_id, "_lag3")) %in% vars))
  z <- filter(d, outcome == o_id) %>% arrange(year, unit_id)
  actuals <- filter(panel, year %in% 2023:2025) %>% arrange(year, unit_id)
  a <- filter(acc, outcome == o_id)
  b <- filter(variants, outcome == o_id, startsWith(model,"A."))
  refit <- filter(annual, outcome == o_id, year == 2023)
  stopifnot(all(z$actual == actuals[[paste0("s_", o_id, "sh")]]),
            all(z$event == (z$actual > 0)), a$n == nrow(z),
            same(a$MAE, mean(abs(z$actual - z$predicted))),
            same(a$RMSE, sqrt(mean((z$actual - z$predicted)^2))),
            same(a$AUC, auc1(z$predicted, z$event)), same(a$AUC, b$AUC),
            same(a$MAE, b$MAE), same(a$RMSE, b$RMSE),
            sum(cv$n[cv$outcome == o_id]) == 7L*nrow(all_units),
            nrow(refit) == 2, same(refit$MAE[1],refit$MAE[2]))
  for (sh in c(.01,.05)) {
    h <- filter(cm, outcome == o_id, share_flagged == sh)
    flags <- unlist(lapply(split(z,z$year), function(x) rank(-x$predicted, ties.method="first") <= round(nrow(x)*sh)))
    stopifnot(nrow(h) == 1, h$TP == sum(flags & z$event), h$FP == sum(flags & !z$event),
              h$TN == sum(!flags & !z$event), h$FN == sum(!flags & z$event),
              same(h$sensitivity, h$TP/(h$TP+h$FN)), same(h$specificity, h$TN/(h$TN+h$FP)))
    if (sh == .05) {
      eq <- filter(equity, outcome == o_id, dimension == "income_group")
      stopifnot(all(flags == z$flag), sum(eq$n) == a$n, sum(eq$TP) == h$TP, sum(eq$FP) == h$FP)
    }
  }
}
w <- get_table("forecast_windows")
i <- match(all_units$unit_id, w$unit_id)
stopifnot(!anyNA(i), all(round(w$school_hours_score[i],2) == all_units$predicted_score))
hist3 <- panel %>% filter(year %in% 2023:2025) %>% group_by(unit_id) %>%
  summarise(across(c(s_pedsh,s_spdsh,s_ksish),sum), .groups = "drop")
j <- match(all_units$unit_id, hist3$unit_id)
stopifnot(all(all_units$ped_crashes_last3yr == hist3$s_pedsh[j]),
          all(all_units$speeding_crashes_last3yr == hist3$s_spdsh[j]),
          all(all_units$ksi_crashes_last3yr == hist3$s_ksish[j]))
for (scenario in c("main", "all_hours")) {
  pos <- if (scenario == "main") w$school_rank else w$all_hours_rank
  stopifnot(identical(w$unit_id[order(pos)][1:20], v$unit_id[v$scenario == scenario]))
}
message("Verified count forecasts, time splits, district coverage, event metrics, group totals and 2026 shortlist.")

# Site replay: the hold-out forecast picks must come from the same predictions as
# 07_model.R, and every method must obey the campus and street rules.
rp <- get_table("site_replay"); pk <- get_table("site_replay_picks"); rs <- get_table("site_replay_summary")
stopifnot(nrow(rp) == 6 * 5 * 3, setequal(rp$year, 2020:2025), nrow(pk) == 6 * 4 * 5,
          all(rs$points[rs$period == "both"] == rs$points[rs$period == "rolling"] + rs$points[rs$period == "holdout"]))
f26 <- d %>% group_by(unit_id, year) %>% summarise(f = sum(predicted * W[outcome]), .groups = "drop")
for (y in 2023:2025) {
  py <- filter(panel, year == y) %>% left_join(filter(f26, year == y) %>% select(unit_id, f), by = "unit_id")
  mine <- choose_sites(py, py$f, conflicts, 5)$unit_id
  theirs <- filter(pk, period == "holdout", method == "forecast", year == y) %>% arrange(position)
  stopifnot(identical(as.integer(mine), as.integer(theirs$unit_id)),
            sum(theirs$points) == rp$points[rp$period == "holdout" & rp$method == "forecast" & rp$year == y & rp$sites_per_year == 5])
}
for (x in split(pk, list(pk$period, pk$method, pk$year), drop = TRUE)) check_sites(x, 5)
cams <- read.csv("outputs/camera_candidates_2026.csv")
for (x in split(cams, cams$list)) { check_sites(x, 10); stopifnot(!is.unsorted(rev(x$both_high_percentile))) }
stopifnot(!any(cams$corridor_cameras_existing[cams$list == "skip_existing_cameras"]))
message("Verified the site replay and the 2026 camera candidates.")
