# _model_spec.R
# School hours = weekdays 07:00–15:59, excluding July and August (see 05).
# Street outcomes and own-type lags use this window. Context stays all-hours.

OUTCOMES <- c("ped", "spd", "ksi")           # pedestrian, speeding-related, killed-or-seriously-injured
W <- c(ksi = 5, ped = 3, spd = 1)            # the city's own scoring weights (March 2025 memo)
EVENT_MIN <- 1L  # any positive school-window score, for evaluation only
RANKINGS <- c("School-hour history" = "city_like", "All-hours history" = "back5",
              "All-hours model" = "p_all", "School-hour model" = "p_score")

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

score_of <- function(ksi, ped, spd) W[["ksi"]] * ksi + W[["ped"]] * ped + W[["spd"]] * spd

# Fit the three Poisson models on `train`, add predictions p_ped / p_spd / p_ksi
# and the combined p_score to `new`.
fit_predict <- function(train, new, rhs = RHS, window = "school") {
  for (o in OUTCOMES) {
    m <- glm(model_formula(o, rhs, window), family = poisson, data = train)
    new[[paste0("p_", o)]] <- predict(m, new, type = "response")
  }
  new$p_score <- score_of(new$p_ksi, new$p_ped, new$p_spd)
  new
}

mae  <- function(p, y) mean(abs(p - y))
rmse <- function(p, y) sqrt(mean((p - y)^2))
auc1 <- function(p, y) {
  if (length(unique(y)) < 2) return(NA_real_)
  as.numeric(pROC::auc(pROC::roc(y, p, quiet = TRUE, direction = "<")))
}

# Confusion matrix for "ranked in the top `share` of streets that year" vs any school-hour event.
top_share_confusion <- function(d, score_col, share) {
  n <- round(share * dplyr::n_distinct(d$unit_id))
  d <- d %>% dplyr::group_by(year) %>%
    dplyr::mutate(flag = rank(-.data[[score_col]], ties.method = "first") <= n) %>% dplyr::ungroup()
  c(AUC = auc1(d[[score_col]], d$event), ranked_per_year = n,
    TP = sum(d$flag & d$event), FP = sum(d$flag & !d$event), FN = sum(!d$flag & d$event), TN = sum(!d$flag & !d$event),
    precision = sum(d$flag & d$event) / sum(d$flag),
    sensitivity = sum(d$flag & d$event) / sum(d$event),
    specificity = sum(!d$flag & !d$event) / sum(!d$event),
    mean_actual_score = mean(d$score[d$flag]))
}


# Fit both windows on the same panel. Keep the original s_* variables intact.
compare_windows <- function(train, new) {
  school <- fit_predict(train, new)
  full <- fit_predict(train, new, window = "all")
  school$p_all <- full$p_score
  school$score <- score_of(new$s_ksish, new$s_pedsh, new$s_spdsh)
  school$all_score <- score_of(new$s_ksi, new$s_ped, new$s_spd)
  school$event <- school$score >= EVENT_MIN
  school$city_like <- score_of(new$s_ksish_lag5, new$s_pedsh_lag5, new$s_spdsh_lag5)
  school$back5 <- score_of(new$s_ksi_lag5, new$s_ped_lag5, new$s_spd_lag5)
  school
}
