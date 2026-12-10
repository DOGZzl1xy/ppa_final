# Out-of-time performance by target year. Refit on preceding years only.
suppressPackageStartupMessages(library(dplyr))
source("scripts/_model_spec.R")
panel <- readRDS("data/processed/panel_street.rds")
fixed <- readRDS("data/processed/model_results.rds")$test
annual <- bind_rows(lapply(2023:2025, function(y) {
  train <- filter(panel, between(year, 2016, y - 1L)) %>% mutate(yr = factor(year))
  new <- filter(panel, year == y) %>% mutate(yr = factor(y - 1L, levels = levels(train$yr)))
  by_outcome(fit_predict(train, new))
}))
results <- bind_rows(fixed = fixed, annual_refit = annual, .id = "fit") %>%
  group_by(fit, year, outcome) %>% count_metrics()
write.csv(results, "outputs/tables/annual_validation.csv", row.names = FALSE)
print(as.data.frame(results))
