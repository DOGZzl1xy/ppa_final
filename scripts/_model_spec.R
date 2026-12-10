# _model_spec.R
# School hours = weekdays 07:00–15:59, excluding July and August (see 05).
# Street outcomes and own-type lags use this window. Context stays all-hours.

OUTCOMES <- c("ped", "spd", "ksi")           # pedestrian, speeding-related, killed-or-seriously-injured
OUTCOME_NAMES <- c(ped = "Pedestrian", spd = "Speeding-related", ksi = "Fatal or serious injury")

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

model_formula <- function(o, rhs = RHS, window = c("school", "all"), prefix = "s_") {
  window <- match.arg(window)
  suffix <- if (window == "all") "" else if (prefix == "z_") "_sh" else "sh"
  # Only the target street (or target campus for model I) uses windowed lags.
  own <- paste0(prefix, "OUT_lag")
  rhs <- gsub(own, paste0(prefix, o, suffix, "_lag"), rhs, fixed = TRUE)
  as.formula(paste0(prefix, o, suffix, " ~ ", gsub("OUT", o, rhs, fixed = TRUE)))
}

fit_predict <- function(train, new, rhs = RHS, window = "school") {
  for (o in OUTCOMES) {
    m <- glm(model_formula(o, rhs, window), family = poisson, data = train)
    new[[paste0("p_", o)]] <- predict(m, new, type = "response")
  }
  new
}

mae  <- function(p, y) mean(abs(p - y))
rmse <- function(p, y) sqrt(mean((p - y)^2))
auc1 <- function(p, y) {
  if (length(unique(y)) < 2) return(NA_real_)
  as.numeric(pROC::auc(pROC::roc(y, p, quiet = TRUE, direction = "<")))
}

# One row per unit, year and type. Each forecast is in crashes per street-year.
by_outcome <- function(d) {
  dplyr::bind_rows(lapply(OUTCOMES, function(o) {
    y <- d[[paste0("s_", o, "sh")]]
    p <- d[[paste0("p_", o)]]
    stopifnot(all(is.finite(p)), all(p >= 0), !anyNA(y))
    data.frame(unit_id = d$unit_id, year = d$year, outcome = o,
               actual = y, predicted = p, event = y > 0)
  }))
}

# Apply the same diagnostic threshold citywide before splitting into groups.
flag_events <- function(x, share = .05) {
  x %>% group_by(outcome, year) %>%
    arrange(desc(predicted), unit_id, .by_group = TRUE) %>%
    mutate(flag = row_number() <= round(n() * share)) %>% ungroup()
}
count_metrics <- function(x) {
  x %>% summarise(n = n(), mean_actual = mean(actual), mean_predicted = mean(predicted),
                  MAE = mae(predicted, actual), RMSE = rmse(predicted, actual),
                  AUC = auc1(predicted, event), .groups = "drop")
}
confusion <- function(x) {
  x %>% summarise(TP = sum(flag & event), FP = sum(flag & !event),
                  FN = sum(!flag & event), TN = sum(!flag & !event),
                  sensitivity = TP / na_if(TP + FN, 0L),
                  specificity = TN / na_if(TN + FP, 0L), .groups = "drop")
}

# Policy weights from the March 2025 OTIS memo. They order streets after the
# forecast is made; they never enter fitting, model choice or error metrics.
W <- c(ksi = 5, ped = 3, spd = 1)
weighted <- function(ksi, ped, spd) W[["ksi"]] * ksi + W[["ped"]] * ped + W[["spd"]] * spd

# Percentile within one year (0-1]. "Both high" keeps the lower of the forecast
# and five-year-history percentiles, so a street needs support from both lists.
# The forecast percentile breaks ties, because history has many zeros.
pct_rank <- function(x) rank(x, ties.method = "average") / length(x)
both_high <- function(forecast, history) {
  pf <- pct_rank(forecast)
  pmin(pf, pct_rank(history)) + 1e-6 * pf
}
