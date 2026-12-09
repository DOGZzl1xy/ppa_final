# Check the rankings and backtest tables after either build.
suppressPackageStartupMessages({library(sf); library(dplyr)})
source("scripts/_selection.R")
get_table <- function(name) read.csv(file.path("outputs", "tables", paste0(name, ".csv")))
p <- get_table("top5_selected")
s <- get_table("top5_summary")
v <- get_table("forecast_scenarios")
o <- get_table("forecast_overlap")
all_units <- read.csv("outputs/ranking_2026_all_streets.csv")
short <- read.csv("outputs/ranking_2026_shortlist.csv")
stopifnot(nrow(p) == 90, nrow(s) == 24, nrow(v) == 120, nrow(o) == 18,
          identical(head(short$unit_id,20), v$unit_id[v$scenario=="main"]),
          !anyDuplicated(short$campus_id), !anyDuplicated(all_units$unit_id),
          identical(short$unit_id, all_units$unit_id[short$rank_all_streets]))
conflicts <- street_conflicts(readRDS("data/processed/street_units.rds"))
check_sites <- function(x, k) {
  stopifnot(nrow(x)==k, !anyDuplicated(x$campus_id), all(x$unit_id %in% all_units$unit_id))
  for (id in x$unit_id) stopifnot(sum(x$unit_id %in% conflicts[[as.character(id)]])==1)
}
check_sites(short,nrow(short))
for (x in split(p, list(p$year,p$method))) check_sites(x,5)
for (x in split(v, v$scenario)) check_sites(x,20)
for (i in seq_len(nrow(s))) {
  a <- p[p$method == s$method[i] & (s$year[i]=="2023-2025" | p$year==s$year[i]),]
  stopifnot(nrow(a)==s$n[i], sum(a$all_hours_score>=8)==s$all_hours_ge_8[i],
            sum(a$school_score>0)==s$events[i],
            abs(mean(a$school_score)-s$mean_school_score[i]) < 1e-8)
}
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
stopifnot(r$target == "school_hours", all(all_units$target_window == r$target),
          all(d$score == score_of(d$s_ksish, d$s_pedsh, d$s_spdsh)),
          all(d$event == (d$score > 0)), all(is.finite(d$p_score)), all(is.finite(d$p_all)))
for (outcome in OUTCOMES) {
  vars <- all.vars(formula(r$models[[outcome]]))
  stopifnot(all(c(paste0("s_", outcome, "sh", c("", "_lag1", "_lag3")), "s_all_lag3",
                  paste0(c("z_", "r_"), outcome, "_lag3")) %in% vars))
}
# Cross-check script 12 against the independent test predictions from script 07.
for (year_id in 2023:2025) for (m in c("school_model","all_hours_model")) {
  sub <- filter(d, year == year_id)
  val <- if (m == "school_model") sub$p_score else sub$p_all
  pick <- choose_sites(sub, val, conflicts, 5L)
  expected <- filter(p, method == m, year == year_id)
  stopifnot(identical(pick$unit_id, expected$unit_id), all(pick$score == expected$school_score))
}
w <- get_table("forecast_windows")
i <- match(all_units$unit_id, w$unit_id)
stopifnot(!anyNA(i), all(round(w$school_hours_score[i],2) == all_units$predicted_score))
panel <- readRDS("data/processed/panel_street.rds")
hist3 <- panel %>% filter(year %in% 2023:2025) %>% group_by(unit_id) %>%
  summarise(across(c(s_pedsh,s_spdsh,s_ksish),sum), .groups = "drop")
j <- match(all_units$unit_id, hist3$unit_id)
stopifnot(all(all_units$ped_crashes_last3yr == hist3$s_pedsh[j]),
          all(all_units$speeding_crashes_last3yr == hist3$s_spdsh[j]),
          all(all_units$ksi_crashes_last3yr == hist3$s_ksish[j]))
# Both model comparison tables must agree with the held-out rankings.
variants <- get_table("models_tried")
ranks <- get_table("models_tried_school_hours")
for (pair in list(c("A.", "School-hour model"), c("H.", "All-hours model"))) {
  stats <- r$compare$top_1pct[pair[2], ]
  a <- variants[startsWith(variants$model, pair[1]), ]
  b <- ranks[ranks$ranking == pair[2], ]
  stopifnot(nrow(a) == 1L, nrow(b) == 1L,
            abs(a$AUC_school_event - stats["AUC"]) < 1e-10,
            abs(b$AUC_any_school_hour_score - stats["AUC"]) < 1e-10,
            a$top1pct_school_events == stats["TP"])
}
sizes <- get_table("replay_by_capacity")
stopifnot(nrow(sizes) == 144, all(sizes$n == sizes$sites_per_year * ifelse(sizes$year == "2023-2025", 3L, 1L)),
          all(sizes$school_points == score_of(sizes$ksi, sizes$ped, sizes$spd)))
for (scenario in c("main", "all_hours")) {
  pos <- if (scenario == "main") w$school_rank else w$all_hours_rank
  stopifnot(identical(w$unit_id[order(pos)][1:20], v$unit_id[v$scenario == scenario]))
}
message("Verified school targets, lags, both replay rankings, overlaps, scores and forecast history.")
