# 09_models_tried.R
# Models we tried and dropped, each compared with the final model on the same
# out-of-time test (train 2016-2022, test 2023-2025).
#   A. final model
#   B. no year fixed effects
#   C. drop the pandemic years 2020-2021 from the training targets
#   D. history only (the street's own past crashes, nothing else)
#   E. without SEPTA bus activity
#   F. with neighbourhood fixed effects
#   G. two-part model: logistic "any crash?" x Poisson "how many, if any"
#   H. all-hours comparator
#   I. campus as the unit instead of campus x street
# Output: outputs/tables/models_tried.csv, outputs/tables/models_tried_campus_unit.csv

suppressPackageStartupMessages({
  library(dplyr)
  library(pROC)
})
options(width = 200)
source("scripts/_model_spec.R")
dir.create("outputs/tables", recursive = TRUE, showWarnings = FALSE)

TRAIN <- 2016:2022; TEST <- 2023:2025
panel <- readRDS("data/processed/panel_street.rds") %>%
  mutate(yr = factor(pmin(year, max(TRAIN))),
         score = score_of(s_ksish, s_pedsh, s_spdsh),
         event = score >= EVENT_MIN)
# neighbourhoods with fewer than 15 street units are pooled into "other"
n_nb <- table(panel$neighborhood[!duplicated(panel$unit_id)])
panel$nb <- ifelse(n_nb[panel$neighborhood] >= 15, panel$neighborhood, "other")

tr <- panel %>% filter(year %in% TRAIN)
te <- panel %>% filter(year %in% TEST)

evaluate <- function(pred, label, note) {
  top <- top_share_confusion(pred, "p_score", 0.01)
  tibble(model = label,
         MAE_score = mae(pred$p_score, pred$score), RMSE_score = rmse(pred$p_score, pred$score),
         MAE_ksi = mae(pred$p_ksi, pred$s_ksish), RMSE_ksi = rmse(pred$p_ksi, pred$s_ksish),
         AUC_school_event = auc1(pred$p_score, pred$event),
         top1pct_school_events = unname(top["TP"]), top1pct_ranked = unname(top["TP"] + top["FP"]),
         notes = note)
}

res <- list()
res$A <- evaluate(fit_predict(tr, te), "A. School-hours model", "(kept)")

res$B <- evaluate(fit_predict(tr, te, rhs = sub(" \\+ yr$", "", RHS)), "B. No year fixed effects",
                  "Similar AUC. Keep year effects to account for citywide shifts.")

res$C <- evaluate(fit_predict(tr %>% filter(!year %in% 2020:2021), te), "C. Drop 2020-2021 from training",
                  "Drops 29% of training rows. Lags still include 2020-2021.")

res$D <- evaluate(fit_predict(tr, te, rhs = "log1p(s_OUT_lag3) + log1p(s_OUT_lag1) + yr"), "D. Own crash history only",
                  "Removes surrounding context, total crash history and road attributes")

res$E <- evaluate(fit_predict(tr, te, rhs = sub(" \\+ log1p\\(bus_activity\\)", "", RHS)), "E. Without SEPTA bus activity",
                  "Tests the 2019 ridership proxy")

res$F <- evaluate(fit_predict(tr, te, rhs = paste(RHS, "+ nb")), "F. + neighbourhood fixed effects",
                  "Adds neighborhood indicators")

# G. two-part model
two_part <- te
for (o in OUTCOMES) {
  y  <- paste0("s_", o, "sh")
  d  <- tr; d$any <- as.integer(d[[y]] > 0)
  f  <- model_formula(o)
  m1 <- glm(update(f, any ~ .), binomial, d)                 # any crash of this type?
  m2 <- glm(f, poisson, tr[tr[[y]] > 0, ])                   # how many, among streets with at least one
  two_part[[paste0("p_", o)]] <- predict(m1, te, type = "response") * predict(m2, te, type = "response")
}
two_part$p_score <- score_of(two_part$p_ksi, two_part$p_ped, two_part$p_spd)
res$G <- evaluate(two_part, "G. Two-part (logistic x Poisson)",
                  "Two models per outcome for sparse counts")

# Compare ranks on the common school target. Count-scale errors are incompatible.
fin <- compare_windows(tr, te)
res$H <- evaluate(mutate(fin, p_score = p_all), "H. All-hours comparator",
                  "Ranking only. Raw all-day counts have different units.")
res$H[, c("MAE_score", "RMSE_score", "MAE_ksi", "RMSE_ksi")] <- NA

out <- bind_rows(res)
cat("\n== Models tried (test 2023-2025; positive school-hour score) ==\n")
print(as.data.frame(out %>% select(-notes) %>% mutate(across(where(is.numeric), ~ round(.x, 3)))))
write.csv(out, "outputs/tables/models_tried.csv", row.names = FALSE)

sh_tab <- bind_rows(lapply(names(RANKINGS), function(m) {
  p <- fin[[RANKINGS[[m]]]]
  tibble(ranking = m, AUC_any_school_hour_score = auc1(p, fin$event),
         AUC_school_score_ge_5 = auc1(p, fin$score >= 5),
         AUC_high_risk_all_hours = auc1(p, fin$all_score >= 8))
}))
cat("\n== Does modelling school hours directly help predict school-hour crashes? ==\n")
print(as.data.frame(sh_tab %>% mutate(across(where(is.numeric), ~ round(.x, 3)))))
write.csv(sh_tab, "outputs/tables/models_tried_school_hours.csv", row.names = FALSE)

sparsity <- bind_rows(lapply(c("s_ped", "s_spd", "s_ksi", "s_pedsh", "s_spdsh", "s_ksish"), function(v)
  tibble(outcome = v, crashes_per_year_all_streets = sum(te[[v]]) / length(TEST), mean_per_street_year = mean(te[[v]]),
         share_zero = mean(te[[v]] == 0))))
cat("\n== How sparse is each outcome? (test years; 'sh' = school hours) ==\n")
print(as.data.frame(sparsity %>% mutate(across(where(is.numeric), ~ round(.x, 3)))))
write.csv(sparsity, "outputs/tables/outcome_sparsity.csv", row.names = FALSE)

# ---- I. campus as the unit ---------------------------------------------------
# One row per campus-year: all fronting streets pooled. Same idea, coarser unit.
cp <- readRDS("data/processed/panel.rds") %>%
  mutate(yr = factor(pmin(year, max(TRAIN))), score = score_of(z_ksi_sh, z_ped_sh, z_spd_sh))
ctr <- cp %>% filter(year %in% TRAIN); cte <- cp %>% filter(year %in% TEST)
crhs <- "log1p(z_OUT_lag3) + log1p(z_OUT_lag1) + log1p(z_all_lag3) + log1p(r_OUT_lag3) + log(corridor_ft) + arterial_share + speed30_share + n_signals + yr"
for (o in OUTCOMES) cte[[paste0("p_", o)]] <- predict(glm(model_formula(o, crhs, prefix = "z_"), poisson, ctr), cte, type = "response")
cte$p_score <- score_of(cte$p_ksi, cte$p_ped, cte$p_spd)
# roll the street model up to the campus (sum of its streets) and compare on the campus's actual score
roll <- fin %>% group_by(campus_id, year) %>% summarise(street_sum = sum(p_score), .groups = "drop") %>%
  inner_join(cte %>% select(campus_id, year, score, p_score), by = c("campus_id", "year")) %>%
  mutate(high = score >= quantile(score, 0.95))
campus_tab <- tibble(
  model = c("I. Campus-unit model", "Street-unit model, summed to campus"),
  AUC_top5pct_campus = c(auc1(roll$p_score, roll$high), auc1(roll$street_sum, roll$high)),
  note = c("Campus aggregation pools different streets",
           "Identifies the street. Summing can count shared crashes more than once."))
cat("\n== Campus as the unit vs street as the unit (ranking campuses by next-year campus score) ==\n")
print(as.data.frame(campus_tab %>% mutate(AUC_top5pct_campus = round(AUC_top5pct_campus, 3))))
write.csv(campus_tab, "outputs/tables/models_tried_campus_unit.csv", row.names = FALSE)
