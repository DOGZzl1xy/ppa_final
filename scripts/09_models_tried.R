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
#   H. school-hours-only outcome (the city's time window)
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
         score    = score_of(s_ksi, s_ped, s_spd),
         score_sh = score_of(s_ksish, s_pedsh, s_spdsh),
         high     = score >= HIGH_RISK)
# neighbourhoods with fewer than 15 street units are pooled into "other"
n_nb <- table(panel$neighborhood[!duplicated(panel$unit_id)])
panel$nb <- ifelse(n_nb[panel$neighborhood] >= 15, panel$neighborhood, "other")

tr <- panel %>% filter(year %in% TRAIN)
te <- panel %>% filter(year %in% TEST)

evaluate <- function(pred, label, note) {
  top <- top_share_confusion(pred, "p_score", 0.01)
  tibble(model = label,
         MAE_score = mae(pred$p_score, pred$score), RMSE_score = rmse(pred$p_score, pred$score),
         MAE_ksi = mae(pred$p_ksi, pred$s_ksi), RMSE_ksi = rmse(pred$p_ksi, pred$s_ksi),
         AUC_high_risk = auc1(pred$p_score, pred$high),
         top1pct_high_risk = unname(top["TP"]), top1pct_ranked = unname(top["TP"] + top["FP"]),
         why_dropped = note)
}

res <- list()
res$A <- evaluate(fit_predict(tr, te), "A. Final model", "(kept)")

res$B <- evaluate(fit_predict(tr, te, rhs = sub(" \\+ yr$", "", RHS)), "B. No year fixed effects",
                  "Same ranking; year effects kept because citywide levels shifted (KSI reporting 2019, pedestrian crashes 2020)")

res$C <- evaluate(fit_predict(tr %>% filter(!year %in% 2020:2021), te), "C. Drop 2020-2021 from training",
                  "No gain, loses 29% of training rows; levels did not return to pre-2020, so there is no 'normal' period to keep")

res$D <- evaluate(fit_predict(tr, te, rhs = "log1p(s_OUT_lag3) + log1p(s_OUT_lag1) + yr"), "D. Own crash history only",
                  "Clearly worse: nearby crashes and street type carry information beyond the street's own past")

res$E <- evaluate(fit_predict(tr, te, rhs = sub(" \\+ log1p\\(bus_activity\\)", "", RHS)), "E. Without SEPTA bus activity",
                  "Bus activity kept: significant for pedestrian crashes, small improvement")

res$F <- evaluate(fit_predict(tr, te, rhs = paste(RHS, "+ nb")), "F. + neighbourhood fixed effects",
                  "No improvement out of time; adds about 50 parameters")

# G. two-part model
two_part <- te
for (o in OUTCOMES) {
  y  <- paste0("s_", o)
  d  <- tr; d$any <- as.integer(d[[y]] > 0)
  f  <- model_formula(o)
  m1 <- glm(update(f, any ~ .), binomial, d)                 # any crash of this type?
  m2 <- glm(f, poisson, tr[tr[[y]] > 0, ])                   # how many, among streets with at least one
  two_part[[paste0("p_", o)]] <- predict(m1, te, type = "response") * predict(m2, te, type = "response")
}
two_part$p_score <- score_of(two_part$p_ksi, two_part$p_ped, two_part$p_spd)
res$G <- evaluate(two_part, "G. Two-part (logistic x Poisson)",
                  "No gain; zeros are not in excess of what Poisson expects, and it doubles the number of models to explain")

# H. school-hours-only outcome: models fitted to weekday 7:00-15:59 crashes in school months
sh <- te
for (o in OUTCOMES) {
  f <- as.formula(gsub(paste0("s_", o, "_lag"), paste0("s_", o, "sh_lag"),
                       sub(paste0("^s_", o), paste0("s_", o, "sh"), deparse1(model_formula(o)))))
  sh[[paste0("p_", o)]] <- predict(glm(f, poisson, tr), te, type = "response")
}
sh$p_score <- score_of(sh$p_ksi, sh$p_ped, sh$p_spd)
res$H <- evaluate(sh, "H. School-hours-only outcome",
                  "Outcome too sparse (98% of street-years have no school-hour KSI crash); the all-hours model ranks school-hour risk just as well")

# H predicts school-hour counts, which are on a smaller scale than the all-hours
# actuals, so its MAE / RMSE are not comparable; only its ranking (AUC, top 1%) is.
res$H[, c("MAE_score", "RMSE_score", "MAE_ksi", "RMSE_ksi")] <- NA

out <- bind_rows(res)
cat("\n== Models tried (test 2023-2025; high-risk = actual all-hours score >= 8) ==\n")
print(as.data.frame(out %>% select(-why_dropped) %>% mutate(across(where(is.numeric), ~ round(.x, 3)))))
write.csv(out, "outputs/tables/models_tried.csv", row.names = FALSE)

# how well does each version rank the SCHOOL-HOUR score? (all-hours vs school-hours model)
fin <- fit_predict(tr, te)
sh_tab <- tibble(
  ranking = c("city formula (5 yrs back, school hours)", "school-hours models (H)", "all-hours models (A, final)"),
  AUC_any_school_hour_score = c(auc1(score_of(te$s_ksish_lag5, te$s_pedsh_lag5, te$s_spdsh_lag5), te$score_sh > 0),
                                auc1(sh$p_score, te$score_sh > 0), auc1(fin$p_score, te$score_sh > 0)),
  AUC_high_risk_all_hours = c(auc1(score_of(te$s_ksish_lag5, te$s_pedsh_lag5, te$s_spdsh_lag5), te$high),
                              auc1(sh$p_score, te$high), auc1(fin$p_score, te$high)))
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
  mutate(yr = factor(pmin(year, max(TRAIN))), score = score_of(z_ksi, z_ped, z_spd))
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
  note = c("Dropped: equally good at ranking campuses, but cannot say WHICH street, and pools streets of very different types",
           "(kept) also identifies the street, at the legal 1,600 ft scale"))
cat("\n== Campus as the unit vs street as the unit (ranking campuses by next-year campus score) ==\n")
print(as.data.frame(campus_tab %>% mutate(AUC_top5pct_campus = round(AUC_top5pct_campus, 3))))
write.csv(campus_tab, "outputs/tables/models_tried_campus_unit.csv", row.names = FALSE)
