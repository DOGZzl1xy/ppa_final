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

# ---- D. One list on the combined score ------------------------------------------
# The product is one ranked list, so we also judge one list: each year's citywide
# top 5% (91 streets) by the 5/3/1 forecast, by five-year history and by both-high.
# A crash street had at least one school-hour pedestrian or KSI crash that year.
panel_all <- readRDS("data/processed/panel_street.rds")
wide <- te %>% select(unit_id, year, outcome, predicted) %>%
  pivot_wider(names_from = outcome, values_from = predicted, names_prefix = "p_") %>%
  left_join(panel_all %>% select(unit_id, year, s_pedsh, s_spdsh, s_ksish, s_pedsh_lag5, s_spdsh_lag5,
                                 s_ksish_lag5, arterial, speed30), by = c("unit_id", "year")) %>%
  left_join(attrs %>% select(unit_id, school_type, income_group, income_uncertain, pct_nocar, pct_poverty), by = "unit_id") %>%
  mutate(forecast = weighted(p_ksi, p_ped, p_spd), history = weighted(s_ksish_lag5, s_pedsh_lag5, s_spdsh_lag5),
         observed = weighted(s_ksish, s_pedsh, s_spdsh), crash = s_pedsh + s_ksish > 0) %>%
  group_by(year) %>% mutate(both_high = both_high(forecast, history)) %>% ungroup()
stopifnot(nrow(wide) == nrow(te) / 3, !anyNA(wide$history))
top_share <- function(v, tie, year, share = .05) {
  f <- logical(length(v))
  for (y in unique(year)) { i <- which(year == y); f[i[order(-v[i], -tie[i])[seq_len(round(length(i) * share))]]] <- TRUE }
  f
}
SCREENS <- c("forecast", "history", "both_high")
for (m in SCREENS) wide[[paste0("flag_", m)]] <- top_share(wide[[m]], wide$forecast, wide$year)
long <- bind_rows(lapply(SCREENS, function(m) mutate(wide, method = m, flag = .data[[paste0("flag_", m)]])))

screen_by <- function(d, key, label) d %>% group_by(method, group = .data[[key]]) %>%
  summarise(street_years = n(), flagged = sum(flag), crash_streets = sum(crash), caught = sum(flag & crash),
            false_alarms = sum(flag & !crash), mean_observed = mean(observed), mean_forecast = mean(forecast), .groups = "drop") %>%
  group_by(method) %>% mutate(share_of_streets = street_years / sum(street_years), share_of_flags = flagged / sum(flagged)) %>%
  ungroup() %>% mutate(caught_rate = caught / crash_streets, false_alarm_rate = false_alarms / (street_years - crash_streets),
                       dimension = label, .before = 1)
screen <- bind_rows(screen_by(long, "income_group", "income"),
                    screen_by(filter(long, !income_uncertain), "income_group", "income (certain only)"),
                    screen_by(filter(long, school_type != "District special education (Widener)"), "school_type", "school type"))
write.csv(screen, "outputs/tables/equity_screen_by_group.csv", row.names = FALSE)
cat("\n== D. One list: flags, crash streets caught and false alarms by group ==\n")
print(as.data.frame(screen %>% filter(dimension != "income (certain only)") %>%
  transmute(dimension, group, method, share_of_streets = round(share_of_streets, 3), share_of_flags = round(share_of_flags, 3),
            caught_rate = round(caught_rate, 3), false_alarm_rate = round(false_alarm_rate, 4))))

# Who enters and who leaves when the forecast replaces five-year history
moves <- wide %>%
  mutate(change = case_when(flag_forecast & flag_history ~ "on both lists", flag_forecast ~ "forecast only",
                            flag_history ~ "history only")) %>%
  filter(!is.na(change)) %>% group_by(change) %>%
  summarise(street_years = n(), crash_share = mean(crash), mean_observed = mean(observed),
            low_income_share = mean(income_group == "Low income"), high_income_share = mean(income_group == "High income"),
            k8_share = mean(school_type == "District K-8"), arterial_share = mean(arterial), .groups = "drop")
write.csv(moves, "outputs/tables/equity_who_moves.csv", row.names = FALSE)
cat("\n== Who moves when the forecast replaces five-year history ==\n"); print(as.data.frame(moves))

# Who pays: descriptive only, no citation data
pays <- bind_rows(mutate(wide, set = "All school streets"),
                  mutate(filter(wide, flag_forecast), set = "Forecast top 5%"),
                  mutate(filter(wide, flag_history), set = "History top 5%")) %>%
  group_by(set) %>%
  summarise(street_years = n(), arterial_share = mean(arterial), speed30_share = mean(speed30),
            households_without_car = mean(pct_nocar, na.rm = TRUE), poverty_rate = mean(pct_poverty, na.rm = TRUE),
            low_income_share = mean(income_group == "Low income"), .groups = "drop")
write.csv(pays, "outputs/tables/equity_screen_context.csv", row.names = FALSE)
print(as.data.frame(pays))

SCOL <- c(forecast = "#2a78d6", both_high = "#eb6834", history = "grey45")
SLAB <- c(forecast = "School-hour forecast", both_high = "Both high", history = "Five-year history")
GROUPS <- c("Low income", "High income", "District K-8", "District high", "Charter", "Private / parochial")
fs <- screen %>% filter(dimension %in% c("income", "school type"), group %in% GROUPS) %>%
  select(method, group, share_of_streets, `Share of flags` = share_of_flags, `Crash streets caught` = caught_rate,
         `Crash-free streets flagged` = false_alarm_rate) %>%
  pivot_longer(c(`Share of flags`, `Crash streets caught`, `Crash-free streets flagged`), names_to = "metric") %>%
  mutate(metric = factor(metric, c("Share of flags", "Crash streets caught", "Crash-free streets flagged")),
         group = factor(group, rev(GROUPS)), method = factor(method, names(SLAB)))
ticks <- fs %>% filter(metric == "Share of flags", method == "forecast") %>% distinct(group, metric, share_of_streets)
g <- ggplot(fs, aes(value, group, colour = method)) +
  geom_point(data = ticks, aes(share_of_streets, group), inherit.aes = FALSE, shape = "|", size = 6, colour = "grey20") +
  geom_point(size = 2.6, position = position_dodge(width = .55)) +
  facet_wrap(~metric, nrow = 1, scales = "free_x") +
  scale_x_continuous(labels = function(x) paste0(round(100 * x), "%"), limits = c(0, NA)) +
  scale_colour_manual(values = SCOL, labels = SLAB) +
  labs(title = "Who is flagged, and who is missed, on one citywide list",
       subtitle = "Top 5% of streets each year, 2023-2025. Black ticks show each group's share of all school streets. A crash street had a school-hour pedestrian or KSI crash.",
       x = NULL, y = NULL) +
  theme_minimal(base_size = 11) +
  theme(plot.title = element_text(face = "bold"), plot.subtitle = element_text(size = 9, colour = "grey30"),
        panel.grid.minor = element_blank(), legend.position = "top", legend.title = element_blank(),
        plot.background = element_rect(fill = "white", colour = NA))
ggsave("figures/equity_screen.png", g, width = 11, height = 4.4, dpi = 150)
