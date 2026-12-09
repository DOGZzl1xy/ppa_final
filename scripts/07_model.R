# 07_model.R
# Fits and validates the model: three Poisson regressions (pedestrian,
# speeding-related and KSI crashes per street per year), combined into one
# score with the city's 5 / 3 / 1 weights.
#   1. out-of-time test: train on target years 2016-2022, test on 2023-2025
#   2. ranking test: does the top of the ranking contain next year's high-risk streets?
#   3. spatial cross-validation: leave one council district out
#   4. Moran's I on test errors
# Course metrics only: MAE, RMSE, ROC/AUC, confusion matrix, sensitivity,
# specificity. (MAPE is undefined here because most actual counts are 0.)
# Output: data/processed/model_results.rds, outputs/tables/*.csv

suppressPackageStartupMessages({
  library(dplyr)
  library(tidyr)
  library(sf)
  library(pROC)
  library(spdep)
})
options(width = 200)
source("scripts/_model_spec.R")
dir.create("outputs/tables", recursive = TRUE, showWarnings = FALSE)

TRAIN <- 2016:2022; TEST <- 2023:2025

units <- readRDS("data/processed/street_units.rds")
panel <- readRDS("data/processed/panel_street.rds") %>%
  mutate(yr    = factor(pmin(year, max(TRAIN))),      # test years reuse the last estimated year effect
         score = score_of(s_ksi, s_ped, s_spd))

tr <- panel %>% filter(year %in% TRAIN)
te <- fit_predict(tr, panel %>% filter(year %in% TEST))
models <- lapply(setNames(OUTCOMES, OUTCOMES), function(o) glm(model_formula(o), poisson, tr))

# ---- 1. out-of-time accuracy, by outcome ------------------------------------
# benchmarks: (a) the same value for every street, (b) the street's own 3-year average
acc <- bind_rows(lapply(c(OUTCOMES, "score"), function(o) {
  y  <- if (o == "score") te$score else te[[paste0("s_", o)]]
  p  <- te[[paste0("p_", o)]]
  b3 <- if (o == "score") score_of(te$s_ksi_lag3, te$s_ped_lag3, te$s_spd_lag3) / 3 else te[[paste0("s_", o, "_lag3")]] / 3
  b0 <- rep(mean(if (o == "score") tr$score else tr[[paste0("s_", o)]]), length(y))
  tibble(outcome = o, mean_actual = mean(y), mean_pred = mean(p), share_zero = mean(y == 0),
         MAE_constant = mae(b0, y), MAE_3yr_avg = mae(b3, y), MAE_model = mae(p, y),
         RMSE_constant = rmse(b0, y), RMSE_3yr_avg = rmse(b3, y), RMSE_model = rmse(p, y),
         AUC_3yr_avg = auc1(b3, y > 0), AUC_model = auc1(p, y > 0))
}))
cat("\n== 1. Out-of-time test (2023-2025), per street-year ==\n(AUC: can the prediction separate streets with at least one such crash from streets with none?)\n")
print(as.data.frame(acc %>% mutate(across(-outcome, ~ round(.x, 3)))))

# calibration: mean predicted vs mean actual score by decile of prediction
calib <- te %>% mutate(decile = ntile(p_score, 10)) %>% group_by(decile) %>%
  summarise(n = n(), predicted = mean(p_score), actual = mean(score), .groups = "drop")
cat("\ncalibration of the combined score (test set, by decile of prediction):\n"); print(as.data.frame(calib %>% mutate(across(c(predicted, actual), ~ round(.x, 2)))))

# ---- 2. backward-looking score vs forecast ----------------------------------
# The product is a ranking, so the test is: of the streets ranked at the very
# top, how many turned out to be high-risk the following year?
te <- te %>% mutate(
  high      = score >= HIGH_RISK,
  city_like = score_of(s_ksish_lag5, s_pedsh_lag5, s_spdsh_lag5),    # city formula: 5 yrs back, school hours
  back5     = score_of(s_ksi_lag5, s_ped_lag5, s_spd_lag5)           # same, all hours
)
methods <- c(`city formula (5 yrs back, school hours)` = "city_like",
             `5 yrs back, all hours` = "back5",
             `forecast (this model)` = "p_score")
cmp <- lapply(c(top_1pct = 0.01, top_5pct = 0.05), function(sh) t(sapply(methods, function(s) top_share_confusion(te, s, sh))))
cat(sprintf("\n== 2. Finding next year's high-risk streets (actual score >= %d: %d of %d street-years, %.1f%%) ==\n",
            HIGH_RISK, sum(te$high), nrow(te), 100 * mean(te$high)))
for (nm in names(cmp)) { cat("\nranked in the", nm, "each year:\n"); print(round(cmp[[nm]], 3)) }

# ---- 3. spatial cross-validation: leave one council district out ------------
logo <- bind_rows(lapply(sort(unique(tr$council)), function(g) {
  h <- fit_predict(tr %>% filter(council != g), tr %>% filter(council == g))
  tibble(council = g, n = nrow(h), mean_score = mean(h$score),
         MAE_ped = mae(h$p_ped, h$s_ped), MAE_spd = mae(h$p_spd, h$s_spd), MAE_ksi = mae(h$p_ksi, h$s_ksi),
         MAE_score = mae(h$p_score, h$score), RMSE_score = rmse(h$p_score, h$score),
         AUC_ksi = auc1(h$p_ksi, h$s_ksi > 0))
}))
ins <- fit_predict(tr, tr)
cv_summary <- tibble(setting = c("in-sample (2016-2022)", "leave-one-council-district-out", "out-of-time (2023-2025)"),
                     MAE_score = c(mae(ins$p_score, ins$score), weighted.mean(logo$MAE_score, logo$n), mae(te$p_score, te$score)))
cat("\n== 3. Leave-one-council-district-out (training years) ==\n")
print(as.data.frame(logo %>% mutate(across(-c(council, n), ~ round(.x, 3)))))
print(as.data.frame(cv_summary %>% mutate(MAE_score = round(MAE_score, 3))))

# ---- 4. Moran's I on test errors ---------------------------------------------
# One error per street (mean over the three test years). Neighbours are the 5
# nearest streets whose crash-counting zones do NOT overlap this street's zone:
# overlapping units share crashes at intersections, so their errors move
# together by construction, which would inflate Moran's I.
err <- te %>% group_by(unit_id) %>%
  summarise(across(c(s_ped, s_spd, s_ksi, score, p_ped, p_spd, p_ksi, p_score), mean), .groups = "drop") %>%
  mutate(e_ped = s_ped - p_ped, e_spd = s_spd - p_spd, e_ksi = s_ksi - p_ksi, e_score = score - p_score)
U  <- units[match(err$unit_id, units$unit_id), ]
xy <- st_coordinates(suppressWarnings(st_centroid(U)))
ov <- st_intersects(st_buffer(U, 50))
d  <- as.matrix(dist(xy))
nb <- lapply(seq_len(nrow(d)), function(i) { o <- order(d[i, ]); o <- o[!(o %in% ov[[i]])]; as.integer(sort(o[1:5])) })
class(nb) <- "nb"; attr(nb, "region.id") <- as.character(seq_len(nrow(d)))
lw <- nb2listw(nb, style = "W")
mi <- bind_rows(lapply(c(actual_score = "score", error_ped = "e_ped", error_spd = "e_spd", error_ksi = "e_ksi", error_score = "e_score"),
                       function(v) { m <- moran.test(err[[v]], lw); tibble(morans_I = unname(m$estimate[1]), p_value = m$p.value) }),
                .id = "variable")
cat("\n== 4. Moran's I (5 nearest non-overlapping streets) ==\n"); print(as.data.frame(mi %>% mutate(across(-variable, ~ round(.x, 4)))))

# ---- coefficients -------------------------------------------------------------
coefs <- bind_rows(lapply(OUTCOMES, function(o) {
  s <- summary(models[[o]])$coefficients
  tibble(model = o, term = gsub(paste0("_", o, "_"), "_OUT_", rownames(s)), estimate = s[, 1], std_error = s[, 2], p_value = s[, 4],
         rate_ratio = exp(s[, 1]))
}))
cat("\n== Coefficients (training fit; OUT = the crash type being modelled) ==\n")
print(as.data.frame(coefs %>% filter(!grepl("^yr|Intercept", term)) %>%
        transmute(model, term, estimate = round(estimate, 3), p = round(p_value, 4)) %>%
        pivot_wider(names_from = model, values_from = c(estimate, p))))

# ---- save ---------------------------------------------------------------------
saveRDS(list(test = te, accuracy = acc, calibration = calib, compare = cmp, logo = logo, cv_summary = cv_summary,
             moran = mi, error_by_unit = err, moran_weights = lw, models = models, coefficients = coefs),
        "data/processed/model_results.rds")
write.csv(acc, "outputs/tables/accuracy_by_outcome.csv", row.names = FALSE)
write.csv(calib, "outputs/tables/calibration_score.csv", row.names = FALSE)
for (nm in names(cmp)) write.csv(data.frame(method = rownames(cmp[[nm]]), cmp[[nm]], check.names = FALSE),
                                 paste0("outputs/tables/ranking_test_", nm, ".csv"), row.names = FALSE)
write.csv(logo, "outputs/tables/spatial_cv_by_council_district.csv", row.names = FALSE)
write.csv(cv_summary, "outputs/tables/cv_summary.csv", row.names = FALSE)
write.csv(mi, "outputs/tables/morans_i.csv", row.names = FALSE)
write.csv(coefs, "outputs/tables/coefficients.csv", row.names = FALSE)
