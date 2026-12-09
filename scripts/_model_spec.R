# _model_spec.R
# The model specification, shared by 07_model.R, 08_rank_2026.R and
# 09_models_tried.R so that all three use exactly the same model.

OUTCOMES <- c("ped", "spd", "ksi")           # pedestrian, speeding-related, killed-or-seriously-injured
W <- c(ksi = 5, ped = 3, spd = 1)            # the city's own scoring weights (March 2025 memo)
HIGH_RISK <- 8                               # "high-risk" street-year: actual score >= 8 (evaluation only)

# Predictors. OUT is replaced by the outcome being modelled.
#   s_ = this street unit, z_ = all fronting streets of the same campus,
#   r_ = ring 800-1,600 ft from the school parcel
#   _lag1 = previous year, _lag3 = sum of the previous three years
RHS <- paste(
  "log1p(s_OUT_lag3) + log1p(s_OUT_lag1)",       # this street's own history of that crash type
  "log1p(s_all_lag3)",                           # all crashes on this street
  "log1p(z_OUT_lag3) + log1p(r_OUT_lag3)",       # the entire campus frontage; the surrounding ring
  "log(street_ft) + factor(street_class) + speed30 + n_signals",
  "log1p(bus_activity)",                         # SEPTA weekday boardings + alightings (proxy for people on foot)
  "yr",                                          # year fixed effect
  sep = " + ")

model_formula <- function(o, rhs = RHS, prefix = "s_", suffix = "") {
  as.formula(paste0(prefix, o, suffix, " ~ ", gsub("OUT", paste0(o, suffix), rhs)))
}

score_of <- function(ksi, ped, spd) W[["ksi"]] * ksi + W[["ped"]] * ped + W[["spd"]] * spd

# Fit the three Poisson models on `train`, add predictions p_ped / p_spd / p_ksi
# and the combined p_score to `new`.
fit_predict <- function(train, new, rhs = RHS) {
  for (o in OUTCOMES) {
    m <- glm(model_formula(o, rhs), family = poisson, data = train)
    new[[paste0("p_", o)]] <- predict(m, new, type = "response")
  }
  new$p_score <- score_of(new$p_ksi, new$p_ped, new$p_spd)
  new
}

mae  <- function(p, y) mean(abs(p - y))
rmse <- function(p, y) sqrt(mean((p - y)^2))
auc1 <- function(p, y) as.numeric(pROC::auc(pROC::roc(y, p, quiet = TRUE, direction = "<")))

# Confusion matrix for "ranked in the top `share` of streets that year" vs "actually high-risk".
top_share_confusion <- function(d, score_col, share) {
  n <- round(share * dplyr::n_distinct(d$unit_id))
  d <- d %>% dplyr::group_by(year) %>%
    dplyr::mutate(flag = rank(-.data[[score_col]], ties.method = "first") <= n) %>% dplyr::ungroup()
  c(AUC = auc1(d[[score_col]], d$high), ranked_per_year = n,
    TP = sum(d$flag & d$high), FP = sum(d$flag & !d$high), FN = sum(!d$flag & d$high), TN = sum(!d$flag & !d$high),
    precision = sum(d$flag & d$high) / sum(d$flag),
    sensitivity = sum(d$flag & d$high) / sum(d$high),
    specificity = sum(!d$flag & !d$high) / sum(!d$high),
    mean_actual_score = mean(d$score[d$flag]))
}

# Variant H uses school-window outcomes and own-street type-specific lags.
# Total street history and campus/ring context still cover all hours.
school_predict <- function(train, new) {
  for (o in OUTCOMES) {
    rhs <- gsub("s_OUT_lag", "s_OUTsh_lag", RHS, fixed = TRUE)
    f <- as.formula(paste0("s_", o, "sh ~ ", gsub("OUT", o, rhs, fixed = TRUE)))
    new[[paste0("p_", o)]] <- predict(glm(f, poisson, train), new, type = "response")
  }
  new$p_score <- score_of(new$p_ksi, new$p_ped, new$p_spd)
  new
}
