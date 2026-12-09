# 11_equity.R
# Who wins, who loses. Four questions, all on the out-of-time test (2023-2025):
#   A. Allocation - where does the top of each ranking land (income, school type,
#      council district), and how does that change when the city's formula is
#      replaced by the forecast?
#   B. Errors     - where is the model wrong, and in which direction? Misses
#      (high-risk street not ranked) leave children unprotected; false alarms
#      (ranked, not high-risk) mean fines without a safety benefit.
#   C. Reporting  - does the crash data itself look different by income group?
#   D. Who pays   - context for where fines would fall (descriptive only).
# Income groups are terciles of tract median household income; because ACS
# margins of error are wide, conclusions compare the LOW and HIGH groups only.
# Widener Memorial (the only special-education campus) is excluded from the
# school-type comparison: one campus is not a group.
# Output: outputs/tables/equity_*.csv, figures/equity_*.png

suppressPackageStartupMessages({
  library(dplyr)
  library(tidyr)
  library(sf)
  library(pROC)
  library(ggplot2)
})
options(width = 200)
source("scripts/_model_spec.R")
dir.create("outputs/tables", recursive = TRUE, showWarnings = FALSE)
dir.create("figures", showWarnings = FALSE)

attrs <- readRDS("data/processed/unit_attributes.rds")
units <- st_drop_geometry(readRDS("data/processed/street_units.rds"))
te <- readRDS("data/processed/model_results.rds")$test %>%
  left_join(attrs %>% select(unit_id, school_type, income_group, income_uncertain, pct_nocar, pct_poverty,
                             pct_black, pct_hisp, pilot), by = "unit_id")

METHODS <- c(`City formula (5 yrs back, school hours)` = "city_like",
             `5 yrs back, all hours` = "back5",
             `Forecast (this model)` = "p_score")
n_units <- n_distinct(te$unit_id)
flag_top <- function(d, col, share) {
  d %>% group_by(year) %>% mutate(.f = rank(-.data[[col]], ties.method = "first") <= round(share * n_units)) %>% pull(.f)
}
for (m in names(METHODS)) for (sh in c(0.01, 0.05)) te[[paste0("top", 100 * sh, "_", METHODS[[m]])]] <- flag_top(te, METHODS[[m]], sh)

# ---- A. allocation ------------------------------------------------------------
alloc_by <- function(group) {
  base <- te %>% count(g = .data[[group]]) %>% mutate(share = n / sum(n)) %>%
    transmute(dimension = group, group = as.character(g), ranking = "All streets", set = "all", street_years = n, share)
  tops <- bind_rows(lapply(names(METHODS), function(m) bind_rows(lapply(c(1, 5), function(p) {
    te[te[[paste0("top", p, "_", METHODS[[m]])]], ] %>% count(g = .data[[group]]) %>%
      complete(g = unique(te[[group]]), fill = list(n = 0)) %>% mutate(share = n / sum(n)) %>%
      transmute(dimension = group, group = as.character(g), ranking = m, set = paste0("top ", p, "%"), street_years = n, share)
  }))))
  bind_rows(base, tops)
}
alloc <- bind_rows(alloc_by("income_group"), alloc_by("school_type"), alloc_by("council"))
write.csv(alloc, "outputs/tables/equity_allocation.csv", row.names = FALSE)

cat("\n== A. Share of top-ranked street-years by income group (test 2023-2025) ==\n")
print(as.data.frame(alloc %>% filter(dimension == "income_group", set %in% c("all", "top 5%")) %>%
  transmute(ranking, group, pct = round(100 * share, 1)) %>% pivot_wider(names_from = group, values_from = pct)))
cat("\n== A. Share of top 5% by school type ==\n")
print(as.data.frame(alloc %>% filter(dimension == "school_type", set %in% c("all", "top 5%")) %>%
  transmute(ranking, group, pct = round(100 * share, 1)) %>% pivot_wider(names_from = group, values_from = pct)))

# who moves in and out of the top 5% when the forecast replaces the city formula
moves <- te %>% mutate(change = case_when(top5_p_score & !top5_city_like ~ "enters (forecast only)",
                                          !top5_p_score & top5_city_like ~ "leaves (city formula only)",
                                          top5_p_score & top5_city_like  ~ "in both", TRUE ~ NA_character_)) %>%
  filter(!is.na(change)) %>% group_by(change) %>%
  summarise(street_years = n(), high_risk_share = mean(high), mean_actual_score = mean(score),
            low_income_share = mean(income_group == "Low income"), high_income_share = mean(income_group == "High income"),
            arterial_share = mean(street_class %in% 2:3), .groups = "drop")
write.csv(moves, "outputs/tables/equity_who_moves.csv", row.names = FALSE)
cat("\n== A. Streets that enter / leave the top 5% when the forecast replaces the city formula ==\n")
print(as.data.frame(moves %>% mutate(across(where(is.numeric), ~ round(.x, 3)))))

# the 2026 shortlist itself
sl <- read.csv("outputs/ranking_2026_shortlist.csv")
sl_comp <- bind_rows(lapply(c(5, 20, 50), function(k) sl %>% filter(shortlist_rank <= k) %>%
  summarise(top = k, low_income = sum(income_group == "Low income"), middle_income = sum(income_group == "Middle income"),
            high_income = sum(income_group == "High income"), district_k8 = sum(school_type == "District K-8"),
            district_high = sum(school_type == "District high"), charter = sum(school_type == "Charter"),
            private_parochial = sum(school_type == "Private / parochial"),
            council_districts_represented = n_distinct(council_district),
            existing_corridor_cameras = sum(corridor_cameras_existing), city_pilot_zones = sum(city_pilot_zone))))
write.csv(sl_comp, "outputs/tables/equity_shortlist_2026_composition.csv", row.names = FALSE)
cat("\n== A. Composition of the 2026 shortlist ==\n"); print(sl_comp)

# ---- B. errors by group -------------------------------------------------------
# Ranked = in the citywide top 5% of the forecast that year (same bar for every group).
err_by <- function(d, group) {
  d %>% group_by(group = .data[[group]]) %>%
    summarise(streets = n_distinct(unit_id), street_years = n(),
              mean_actual = mean(score), mean_predicted = mean(p_score),
              bias = mean(p_score - score),                         # > 0: over-predicted
              MAE = mae(p_score, score), RMSE = rmse(p_score, score),
              AUC = if (n_distinct(high) == 2) auc1(p_score, high) else NA_real_,
              high_risk = sum(high), ranked = sum(top5_p_score),
              TP = sum(top5_p_score & high), FP = sum(top5_p_score & !high),
              FN = sum(!top5_p_score & high), TN = sum(!top5_p_score & !high),
              sensitivity = TP / (TP + FN),                         # share of high-risk streets that were ranked
              miss_rate = FN / (TP + FN),                           # high-risk but not ranked: children unprotected
              false_alarm_rate = FP / (FP + TN),                    # ranked but not high-risk: fines without benefit
              precision = TP / (TP + FP), .groups = "drop") %>%
    mutate(dimension = group, .before = 1)
}
err_income <- err_by(te, "income_group")
err_type   <- err_by(te %>% filter(school_type != "District special education (Widener)"), "school_type")
# robustness: only campuses whose income group is not in doubt
err_income_certain <- err_by(te %>% filter(!income_uncertain), "income_group") %>% mutate(dimension = "income_group (certain only)")
errs <- bind_rows(err_income, err_income_certain, err_type)
write.csv(errs, "outputs/tables/equity_errors_by_group.csv", row.names = FALSE)
show <- function(x) as.data.frame(x %>% transmute(group, streets, mean_actual = round(mean_actual, 2), bias = round(bias, 2), MAE = round(MAE, 2),
  RMSE = round(RMSE, 2), AUC = round(AUC, 3), high_risk, ranked, TP, FN, FP, miss_rate = round(miss_rate, 2), false_alarm_rate = round(false_alarm_rate, 3)))
cat("\n== B. Errors by income group ==\n"); print(show(err_income))
cat("\n== B. Same, only campuses whose income group is certain ==\n"); print(show(err_income_certain))
cat("\n== B. Errors by school type (Widener excluded) ==\n"); print(show(err_type))

# the same comparison for the city's formula: does the forecast miss fewer in each group?
miss_cmp <- bind_rows(lapply(names(METHODS), function(m) {
  f <- paste0("top5_", METHODS[[m]])
  te %>% group_by(group = income_group) %>%
    summarise(ranking = m, high_risk = sum(high), found = sum(.data[[f]] & high), miss_rate = 1 - found / high_risk, .groups = "drop")
}))
write.csv(miss_cmp, "outputs/tables/equity_miss_rate_by_method.csv", row.names = FALSE)
cat("\n== B. Miss rate by income group, each ranking (top 5%) ==\n")
print(as.data.frame(miss_cmp %>% transmute(ranking, group, miss = round(miss_rate, 2)) %>% pivot_wider(names_from = group, values_from = miss)))

# ---- C. reporting check -------------------------------------------------------
# If minor crashes go unreported more often in some neighbourhoods, serious
# crashes make up a larger share of what IS reported there. Indirect evidence only.
panel <- readRDS("data/processed/panel_street.rds") %>%
  left_join(attrs %>% select(unit_id, income_group), by = "unit_id") %>%
  mutate(period = ifelse(year <= 2019, "2016-2019", "2021-2025")) %>% filter(year >= 2016, year != 2020)
report <- panel %>% group_by(income_group, period) %>%
  summarise(streets = n_distinct(unit_id), crashes_per_street_year = mean(s_all),
            ksi_per_street_year = mean(s_ksi), ped_per_street_year = mean(s_ped),
            ksi_share_of_reported = sum(s_ksi) / sum(s_all), ped_share_of_reported = sum(s_ped) / sum(s_all), .groups = "drop")
write.csv(report, "outputs/tables/equity_reporting_check.csv", row.names = FALSE)
cat("\n== C. Reported crashes by income group ==\n"); print(as.data.frame(report %>% mutate(across(where(is.numeric), ~ round(.x, 3)))))

# ---- D. who pays: context -----------------------------------------------------
ctx <- bind_rows(
  te %>% mutate(set = "All streets"),
  te %>% filter(top5_p_score) %>% mutate(set = "Top 5% of forecast"),
  te %>% filter(top1_p_score) %>% mutate(set = "Top 1% of forecast")
) %>% group_by(set) %>%
  summarise(street_years = n(), on_arterial = mean(street_class %in% 2:3), speed_limit_30plus = mean(speed30),
            households_without_car = mean(pct_nocar, na.rm = TRUE), poverty_rate = mean(pct_poverty, na.rm = TRUE),
            low_income_share = mean(income_group == "Low income"), .groups = "drop")
write.csv(ctx, "outputs/tables/equity_who_pays_context.csv", row.names = FALSE)
cat("\n== D. Context: what kind of street and neighbourhood is ranked at the top ==\n")
print(as.data.frame(ctx %>% mutate(across(where(is.numeric), ~ round(.x, 3)))))

# ---- figures ------------------------------------------------------------------
BLUE <- "#2a78d6"; ORANGE <- "#eb6834"
base <- theme_minimal(base_size = 11) +
  theme(plot.title = element_text(face = "bold"), plot.subtitle = element_text(size = 9, colour = "grey30"),
        panel.grid.minor = element_blank(), panel.grid.major.y = element_blank(),
        plot.background = element_rect(fill = "white", colour = NA), legend.position = "top", legend.title = element_blank())

fa <- alloc %>% filter(dimension == "income_group", set %in% c("all", "top 5%"), group != "Middle income") %>%
  mutate(ranking = factor(ranking, levels = rev(c("All streets", names(METHODS)))),
         group = factor(group, levels = c("Low income", "High income")))
g <- ggplot(fa, aes(share, ranking, fill = group)) + geom_col(position = position_dodge(width = .7), width = .65) +
  geom_text(aes(label = paste0(round(100 * share), "%")), position = position_dodge(width = .7), hjust = -0.15, size = 3.2) +
  scale_fill_manual(values = c("Low income" = BLUE, "High income" = ORANGE)) +
  scale_x_continuous(labels = function(x) paste0(round(100 * x), "%"), limits = c(0, 0.85)) +
  labs(title = "The forecast shifts priority toward low-income neighbourhoods",
       subtitle = "Share of the top 5% of each ranking (test years 2023-2025) in low- and high-income tracts.\nFirst row: share of all school-zone streets. Middle-income tracts not shown.", x = NULL, y = NULL) + base
ggsave("figures/equity_allocation.png", g, width = 8, height = 4.2, dpi = 150)

fb <- bind_rows(err_income %>% filter(group != "Middle income"), err_type) %>%
  select(group, `Missed: high-risk but not ranked` = miss_rate, `Ranked but not high-risk` = false_alarm_rate, high_risk) %>%
  pivot_longer(c(`Missed: high-risk but not ranked`, `Ranked but not high-risk`)) %>%
  mutate(group = factor(group, levels = rev(c("Low income", "High income", "District K-8", "District high", "Charter", "Private / parochial"))))
g <- ggplot(fb, aes(value, group)) + geom_col(fill = BLUE, width = .6) +
  geom_text(aes(label = paste0(round(100 * value, ifelse(value < .1, 1, 0)), "%")), hjust = -0.15, size = 3.2) +
  facet_wrap(~name, scales = "free_x") + scale_x_continuous(labels = function(x) paste0(round(100 * x), "%"), expand = expansion(mult = c(0, .25))) +
  labs(title = "Where the model's mistakes fall",
       subtitle = "Test years 2023-2025; ranked = citywide top 5% of the forecast. Left: share of each group's high-risk street-years that were\nnot ranked. Right: share of each group's other street-years that were ranked.", x = NULL, y = NULL) + base
ggsave("figures/equity_errors.png", g, width = 9, height = 4.2, dpi = 150)
message("equity tables and figures written")
