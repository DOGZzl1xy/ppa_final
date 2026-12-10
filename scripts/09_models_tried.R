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
#   J. + school type
#   K. + five-year school-hour history of the same type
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
  mutate(yr = factor(pmin(year, max(TRAIN))))
# neighbourhoods with fewer than 15 street units are pooled into "other"
n_nb <- table(panel$neighborhood[!duplicated(panel$unit_id)])
panel$nb <- ifelse(n_nb[panel$neighborhood] >= 15, panel$neighborhood, "other")

tr <- panel %>% filter(year %in% TRAIN)
te <- panel %>% filter(year %in% TEST)

evaluate <- function(pred, label, note) {
  by_outcome(pred) %>% group_by(outcome) %>% count_metrics() %>%
    mutate(model = label, notes = note, .before = 1)
}

res <- list()
res$A <- evaluate(fit_predict(tr, te), "A. School-hours model", "(kept)")

res$B <- evaluate(fit_predict(tr, te, rhs = sub(" \\+ yr$", "", RHS)), "B. No year fixed effects",
                  "Tests whether year effects help account for citywide shifts.")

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
res$G <- evaluate(two_part, "G. Two-part (logistic x Poisson)", "Two fits per outcome")

# All-day counts have a different scale. Record only discrimination for the
# school-hour event per type in the model development appendix.
res$H <- evaluate(fit_predict(tr, te, window = "all"), "H. All hours",
                  "Different count target. Only school-hour presence AUC is comparable.") %>%
  mutate(across(c(mean_predicted, MAE, RMSE), ~ NA_real_))
# J. School type: younger children walk to different streets. Widener, the only
# special-education campus, is pooled with district K-8.
stypes <- readRDS("data/processed/unit_attributes.rds") %>%
  transmute(unit_id, stype = ifelse(school_type == "District special education (Widener)", "District K-8", school_type))
trJ <- left_join(tr, stypes, by = "unit_id"); teJ <- left_join(te, stypes, by = "unit_id")
predJ <- fit_predict(trJ, teJ, rhs = paste(RHS, "+ stype"))
res$J <- evaluate(predJ, "J. + school type", "Same AUC; see models_tried_k8.csv for K-8 detection")

# K. Five-year history, the window the city uses. Five-year lags start in 2018,
# so glm drops the 2016-2017 training rows.
res$K <- evaluate(fit_predict(tr, te, rhs = paste(RHS, "+ log1p(s_OUT_lag5)")), "K. + five-year history",
                  "Trains on 2018-2022 because five-year lags start in 2018")

# K-8 detection on one combined list: top 5% a year by the 5/3/1 forecast
k8_caught <- function(pred) {
  p <- pred %>% select(-any_of("stype")) %>% left_join(stypes, by = "unit_id") %>%
    mutate(score = weighted(p_ksi, p_ped, p_spd), crash = s_pedsh + s_ksish > 0) %>%
    group_by(year) %>% mutate(flag = rank(-score, ties.method = "first") <= round(n() * .05)) %>% ungroup()
  p %>% group_by(k8 = stype == "District K-8") %>%
    summarise(crash_streets = sum(crash), caught = sum(flag & crash), caught_rate = caught / crash_streets, .groups = "drop")
}
k8 <- bind_rows(`A. School-hours model` = k8_caught(fit_predict(tr, te)), `J. + school type` = k8_caught(predJ), .id = "model")
write.csv(k8, "outputs/tables/models_tried_k8.csv", row.names = FALSE)
print(as.data.frame(k8))

out <- bind_rows(res)
print(as.data.frame(out %>% select(-notes)))
write.csv(out, "outputs/tables/models_tried.csv", row.names = FALSE)

sparsity <- bind_rows(lapply(c("s_ped", "s_spd", "s_ksi", "s_pedsh", "s_spdsh", "s_ksish"), function(v)
  tibble(outcome = v, crashes_per_year_all_streets = sum(te[[v]]) / length(TEST), mean_per_street_year = mean(te[[v]]),
         share_zero = mean(te[[v]] == 0))))
cat("\n== How sparse is each outcome? (test years; 'sh' = school hours) ==\n")
print(as.data.frame(sparsity %>% mutate(across(where(is.numeric), ~ round(.x, 3)))))
write.csv(sparsity, "outputs/tables/outcome_sparsity.csv", row.names = FALSE)

# ---- I. campus as the unit ---------------------------------------------------
# One row per campus-year: all fronting streets pooled. Same idea, coarser unit.
cp <- readRDS("data/processed/panel.rds") %>%
  mutate(yr = factor(pmin(year, max(TRAIN))))
ctr <- cp %>% filter(year %in% TRAIN); cte <- cp %>% filter(year %in% TEST)
crhs <- "log1p(z_OUT_lag3) + log1p(z_OUT_lag1) + log1p(z_all_lag3) + log1p(r_OUT_lag3) + log(corridor_ft) + arterial_share + speed30_share + n_signals + yr"
for (o in OUTCOMES) cte[[paste0("p_", o)]] <- predict(glm(model_formula(o, crhs, prefix = "z_"), poisson, ctr), cte, type = "response")
campus_tab <- bind_rows(lapply(OUTCOMES, function(o) {
  y <- cte[[paste0("z_", o, "_sh")]]
  p <- cte[[paste0("p_", o)]]
  tibble(outcome = o, unit = "campus", n = length(y), MAE = mae(p, y),
         RMSE = rmse(p, y), AUC = auc1(p, y > 0))
}))
write.csv(campus_tab, "outputs/tables/models_tried_campus_unit.csv", row.names = FALSE)
