# Validate three school-hour count forecasts on later years and unseen districts.
suppressPackageStartupMessages({
  library(dplyr)
  library(tidyr)
  library(sf)
  library(pROC)
  library(spdep)
})
source("scripts/_model_spec.R")
dir.create("outputs/tables", recursive = TRUE, showWarnings = FALSE)
units <- readRDS("data/processed/street_units.rds")
panel <- readRDS("data/processed/panel_street.rds") %>% mutate(yr = factor(pmin(year, 2022)))
tr <- filter(panel, between(year, 2016, 2022))
test <- filter(panel, between(year, 2023, 2025))
models <- lapply(setNames(OUTCOMES, OUTCOMES), function(o) glm(model_formula(o), poisson, tr))
for (o in OUTCOMES) test[[paste0("p_", o)]] <- predict(models[[o]], test, type = "response")
te <- flag_events(by_outcome(test))
acc <- count_metrics(group_by(te, outcome))
cm <- bind_rows(lapply(c(.01, .05), function(share) {
  flag_events(te, share) %>% group_by(outcome) %>% confusion() %>%
    mutate(share_flagged = share, .before = 1)
}))
print(acc)
print(cm)

# Leave each council district out of estimation. Pool held-out errors across folds.
held <- bind_rows(lapply(sort(unique(tr$council)), function(g) {
  pred <- fit_predict(filter(tr, council != g), filter(tr, council == g))
  by_outcome(pred) %>% mutate(council = g)
}))
logo <- count_metrics(group_by(held, council, outcome))
cv_summary <- bind_rows(in_sample = by_outcome(fit_predict(tr, tr)), spatial_cv = held,
                        out_of_time = te, .id = "setting") %>%
  group_by(setting, outcome) %>% count_metrics()
print(cv_summary)

# Use five nearest street units with non-overlapping 50 ft counting zones.
err <- te %>% group_by(unit_id, outcome) %>%
  summarise(error = mean(actual - predicted), .groups = "drop") %>% arrange(outcome, unit_id)
ids <- sort(unique(err$unit_id))
U <- units[match(ids, units$unit_id), ]
xy <- st_coordinates(suppressWarnings(st_centroid(U)))
ov <- st_intersects(st_buffer(U, 50))
d  <- as.matrix(dist(xy))
nb <- lapply(seq_len(nrow(d)), function(i) { o <- order(d[i, ]); o <- o[!(o %in% ov[[i]])]; as.integer(sort(o[1:5])) })
class(nb) <- "nb"; attr(nb, "region.id") <- as.character(seq_len(nrow(d)))
lw <- nb2listw(nb, style = "W")
mi <- bind_rows(lapply(OUTCOMES, function(o) {
  z <- filter(err, outcome == o)
  stopifnot(identical(ids, z$unit_id))
  m <- moran.test(z$error, lw, alternative = "greater")
  tibble(outcome = o, morans_I = unname(m$estimate[1]), p_value = m$p.value)
}))
print(mi)

# ---- coefficients -------------------------------------------------------------
coefs <- bind_rows(lapply(OUTCOMES, function(o) {
  s <- summary(models[[o]])$coefficients
  tibble(model = o, term = gsub(paste0("_", o, "(sh)?_"), "_OUT\\1_", rownames(s)), estimate = s[, 1], std_error = s[, 2], p_value = s[, 4],
         rate_ratio = exp(s[, 1]))
}))
cat("\n== Coefficients (training fit; OUT = the crash type being modelled) ==\n")
print(as.data.frame(coefs %>% filter(!grepl("^yr|Intercept", term)) %>%
        transmute(model, term, estimate = round(estimate, 3), p = round(p_value, 4)) %>%
        pivot_wider(names_from = model, values_from = c(estimate, p))))

saveRDS(list(target = "school_hours", test = te, accuracy = acc, confusion = cm,
             logo = logo, cv_summary = cv_summary, moran = mi, error_by_unit = err,
             moran_weights = lw, models = models, coefficients = coefs),
        "data/processed/model_results.rds")
write.csv(acc, "outputs/tables/accuracy_by_outcome.csv", row.names = FALSE)
write.csv(cm, "outputs/tables/confusion_by_outcome.csv", row.names = FALSE)
write.csv(logo, "outputs/tables/spatial_cv_by_council_district.csv", row.names = FALSE)
write.csv(cv_summary, "outputs/tables/cv_summary.csv", row.names = FALSE)
write.csv(mi, "outputs/tables/morans_i.csv", row.names = FALSE)
write.csv(coefs, "outputs/tables/coefficients.csv", row.names = FALSE)
