# Group diagnostics use a common citywide threshold for each outcome and year.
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
te <- readRDS("data/processed/model_results.rds")$test %>%
  left_join(attrs %>% select(unit_id, school_type, income_group, income_uncertain,
                             council, pct_nocar, pct_poverty), by = "unit_id")
stopifnot(!anyNA(te$income_group), !anyNA(te$school_type))
alloc_by <- function(key) {
  bind_rows(te %>% mutate(set = "All streets"), filter(te, flag) %>% mutate(set = "Flagged")) %>%
    count(outcome, set, group = .data[[key]], name = "street_years") %>%
    complete(outcome, set, group, fill = list(street_years = 0L)) %>%
    group_by(outcome, set) %>% mutate(share = street_years / sum(street_years)) %>%
    ungroup() %>% mutate(dimension = key, group = as.character(group))
}
alloc <- bind_rows(lapply(c("income_group", "school_type", "council"), alloc_by))
write.csv(alloc, "outputs/tables/equity_allocation.csv", row.names = FALSE)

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

# Each comparison uses the same flags as the overall confusion matrix.
err_by <- function(d, key, label = key) {
  groups <- d %>% group_by(outcome, group = .data[[key]])
  left_join(count_metrics(groups), confusion(groups), by = c("outcome", "group")) %>%
    mutate(dimension = label, .before = 1)
}
errs <- bind_rows(err_by(te, "income_group"),
  err_by(filter(te, !income_uncertain), "income_group", "income_group (certain only)"),
  err_by(filter(te, school_type != "District special education (Widener)"), "school_type"))
write.csv(errs, "outputs/tables/equity_errors_by_group.csv", row.names = FALSE)
print(as.data.frame(errs))

# ---- C. reporting check -------------------------------------------------------
# If minor crashes go unreported more often in some neighbourhoods, serious
# crashes make up a larger share of what IS reported there. Indirect evidence only.
panel <- readRDS("data/processed/panel_street.rds") %>%
  left_join(attrs %>% select(unit_id, income_group), by = "unit_id") %>%
  mutate(period = ifelse(year <= 2019, "2016-2019", "2021-2025")) %>% filter(year >= 2016, year != 2020)
report <- panel %>% group_by(income_group, period) %>%
  summarise(streets = n_distinct(unit_id), crashes_per_street_year = mean(s_allsh),
            ksi_per_street_year = mean(s_ksish), ped_per_street_year = mean(s_pedsh),
            ksi_share_of_reported = sum(s_ksish) / sum(s_allsh), ped_share_of_reported = sum(s_pedsh) / sum(s_allsh), .groups = "drop")
write.csv(report, "outputs/tables/equity_reporting_check.csv", row.names = FALSE)
cat("\n== C. Reported crashes by income group ==\n"); print(as.data.frame(report %>% mutate(across(where(is.numeric), ~ round(.x, 3)))))

# Descriptive context only. No citation or driver records are available.
ctx <- bind_rows(te %>% mutate(set = "All streets"), filter(te, flag) %>% mutate(set = "Flagged")) %>%
  group_by(outcome, set) %>%
  summarise(street_years = n(), households_without_car = mean(pct_nocar, na.rm = TRUE),
            poverty_rate = mean(pct_poverty, na.rm = TRUE),
            low_income_share = mean(income_group == "Low income"), .groups = "drop")
write.csv(ctx, "outputs/tables/equity_who_pays_context.csv", row.names = FALSE)

# ---- figures ------------------------------------------------------------------
BLUE <- "#2a78d6"; ORANGE <- "#eb6834"
base <- theme_minimal(base_size = 11) +
  theme(plot.title = element_text(face = "bold"), plot.subtitle = element_text(size = 9, colour = "grey30"),
        panel.grid.minor = element_blank(), panel.grid.major.y = element_blank(),
        plot.background = element_rect(fill = "white", colour = NA), legend.position = "top", legend.title = element_blank())

fa <- alloc %>% filter(dimension == "income_group", group != "Middle income") %>%
  mutate(panel = OUTCOME_NAMES[outcome], set = factor(set, c("Flagged", "All streets")))
g <- ggplot(fa, aes(share, set, fill = group)) + geom_col(position = position_dodge(.7), width = .65) +
  geom_text(aes(label = sprintf("%.1f%%", 100 * share)), position = position_dodge(.7), hjust = -.1, size = 3) +
  facet_wrap(~panel, nrow = 1) + scale_fill_manual(values = c("Low income" = BLUE, "High income" = ORANGE)) +
  scale_x_continuous(labels = function(x) paste0(round(100 * x), "%"), limits = c(0, .85)) +
  labs(title = "Which neighbourhoods appear in each screen?",
       subtitle = "Share of street-years in low- and high-income tracts, 2023–2025. Each screen flags the highest 5% of predicted counts per year.",
       x = NULL, y = NULL) + base
ggsave("figures/equity_allocation.png", g, width = 11, height = 3.8, dpi = 150)

fb <- errs %>% filter(dimension %in% c("income_group", "school_type"), group != "Middle income") %>%
  mutate(panel = OUTCOME_NAMES[outcome],
         group = factor(group, levels = rev(c("Low income", "High income", "District K-8", "District high", "Charter", "Private / parochial"))))
g <- ggplot(fb, aes(MAE, group)) + geom_col(fill = BLUE, width = .55) +
  geom_text(aes(label = sprintf("%.3f", MAE)), hjust = -.12, size = 3) +
  facet_wrap(~panel, nrow = 1, scales = "free_x") + scale_x_continuous(expand = expansion(mult = c(0, .35))) +
  labs(title = "School-hour count errors by group",
       subtitle = "Mean absolute error in reported crashes per street-year, 2023–2025. Panel scales vary. Higher crash frequency can also raise absolute error.",
       x = "Mean absolute error", y = NULL) + base
ggsave("figures/equity_errors.png", g, width = 11, height = 4.3, dpi = 150)

# The final product is one priority list. Describe how its highest-ranked 5%
# is distributed across groups, without using policy weights to validate counts.
screen <- te %>% select(unit_id, year, outcome, actual, predicted) %>%
  pivot_wider(names_from = outcome, values_from = c(actual, predicted)) %>%
  left_join(attrs %>% select(unit_id, income_group, income_uncertain, school_type), by = "unit_id") %>%
  mutate(priority = 5 * predicted_ksi + 3 * predicted_ped + predicted_spd,
         pedestrian_or_ksi = actual_ped + actual_ksi > 0) %>%
  group_by(year) %>% arrange(desc(priority), unit_id, .by_group = TRUE) %>%
  mutate(flag = row_number() <= round(n() * .05)) %>% ungroup()
summarise_screen <- function(d, key, label = key) d %>%
  group_by(group = .data[[key]]) %>%
  summarise(street_years = n(), flagged = sum(flag), positive = sum(pedestrian_or_ksi),
            found = sum(flag & pedestrian_or_ksi), false_alarms = sum(flag & !pedestrian_or_ksi),
            .groups = "drop") %>%
  mutate(dimension = label, share_of_streets = street_years / sum(street_years),
         share_of_flags = flagged / sum(flagged), sensitivity = found / positive,
         false_alarm_rate = false_alarms / (street_years - positive), .before = 1)
screen_groups <- bind_rows(
  summarise_screen(screen, "income_group"),
  summarise_screen(filter(screen, !income_uncertain), "income_group", "income_group_certain"),
  summarise_screen(filter(screen, school_type != "District special education (Widener)"), "school_type"))
write.csv(screen_groups, "outputs/tables/equity_screen_by_group.csv", row.names = FALSE)

fig <- filter(screen_groups, dimension %in% c("income_group", "school_type"),
              group != "Middle income") %>%
  mutate(panel = ifelse(dimension == "income_group", "Tract income", "School type"))
g <- ggplot(fig, aes(share_of_flags, reorder(group, share_of_flags))) +
  geom_col(fill = BLUE, width = .65) +
  geom_text(aes(label = sprintf("%.0f%%", 100 * share_of_flags)), hjust = -.1, size = 3) +
  facet_wrap(~panel, scales = "free_y") +
  scale_x_continuous(labels = function(x) paste0(round(100 * x), "%"),
                     expand = expansion(mult = c(0, .3))) +
  labs(title = "Who appears in the combined 5% priority screen?",
       subtitle = "2023–2025 held-out years. Each year's top 5% uses policy weights. Middle-income tracts are omitted from this figure.",
       x = "Share of flagged street-years", y = NULL) + base
ggsave("figures/equity_screen.png", g, width = 9, height = 4.4, dpi = 150)
