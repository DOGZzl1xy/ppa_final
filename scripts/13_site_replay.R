# 13_site_replay.R
# Replays the decision itself. Each year every method picks sites under the same
# rules as the 2026 list (one street per campus, no overlapping zones on one
# street), and we count the school-hour crashes that followed.
#   forecast   school-hour Poisson forecasts, weighted 5/3/1 (this project)
#   history    previous five years of school-hour crashes, weighted 5/3/1
#              (the city's formula applied to our street units)
#   both_high  the lower of the forecast and history percentiles
#   all_hours  all-hours Poisson forecasts, weighted 5/3/1 (the main branch)
#   hindsight  the year's own crashes: the best any list could have done
# Two periods:
#   rolling  2020-2022, refit each year on 2016 through the year before. These
#            years sit inside the training window and played no part in model choice.
#   holdout  2023-2025, coefficients fixed at 2016-2022, as in 07_model.R.
# Output: outputs/tables/site_replay*.csv, figures/site_replay.png, figures/five_sites_by_year.png

suppressPackageStartupMessages({
  library(dplyr)
  library(tidyr)
  library(sf)
  library(ggplot2)
})
source("scripts/_model_spec.R")
source("scripts/_selection.R")
dir.create("outputs/tables", recursive = TRUE, showWarnings = FALSE)
dir.create("figures", showWarnings = FALSE)

panel <- readRDS("data/processed/panel_street.rds")
conflicts <- street_conflicts(readRDS("data/processed/street_units.rds"))
METHODS <- c("forecast", "history", "both_high", "all_hours", "hindsight")
K_MAX <- 183L   # 10% of street units; the curve figure runs to here

score_years <- function(train_years, target_years) {
  tr <- filter(panel, year %in% train_years) %>% mutate(yr = factor(year))
  d  <- filter(panel, year %in% target_years) %>%
    mutate(yr = factor(pmin(year, max(train_years)), levels = levels(tr$yr)))
  s <- fit_predict(tr, d)
  a <- fit_predict(tr, d, window = "all")
  s %>% mutate(forecast  = weighted(p_ksi, p_ped, p_spd),
               all_hours = weighted(a$p_ksi, a$p_ped, a$p_spd),
               history   = weighted(s_ksish_lag5, s_pedsh_lag5, s_spdsh_lag5),
               observed  = weighted(s_ksish, s_pedsh, s_spdsh)) %>%
    group_by(year) %>%
    mutate(both_high = both_high(forecast, history),
           hindsight = observed + 1e-6 * pct_rank(forecast)) %>%
    ungroup()
}
stopifnot(!anyNA(filter(panel, year >= 2020)$s_ksish_lag5))
scored <- bind_rows(
  rolling = bind_rows(lapply(2020:2022, function(y) score_years(2016:(y - 1L), y))),
  holdout = score_years(2016:2022, 2023:2025), .id = "period")

picks <- scored %>% group_by(period, year) %>%
  group_modify(function(d, key) bind_rows(lapply(METHODS, function(m)
    choose_sites(d, d[[m]], conflicts, K_MAX) %>% mutate(method = m, position = row_number())))) %>%
  ungroup()

capacity <- function(k) picks %>% filter(position <= k) %>%
  group_by(period, year, method) %>%
  summarise(sites_per_year = k, points = sum(observed), ped = sum(s_pedsh), spd = sum(s_spdsh),
            ksi = sum(s_ksish), sites_with_crash = sum(observed > 0), .groups = "drop")
replay <- bind_rows(lapply(c(5L, 18L, 91L), capacity))
write.csv(replay, "outputs/tables/site_replay.csv", row.names = FALSE)

summary_tab <- bind_rows(replay, mutate(replay, period = "both")) %>%
  group_by(period, method, sites_per_year) %>%
  summarise(years = n(), points = sum(points), ped = sum(ped), spd = sum(spd), ksi = sum(ksi),
            sites_with_crash = sum(sites_with_crash), .groups = "drop") %>%
  group_by(period, sites_per_year) %>%
  mutate(share_of_hindsight = points / points[method == "hindsight"]) %>% ungroup()
write.csv(summary_tab, "outputs/tables/site_replay_summary.csv", row.names = FALSE)

top5 <- picks %>% filter(position <= 5L, method != "hindsight") %>%
  transmute(period, year, method, position, unit_id, campus_id, school = campus_name, street = stname,
            ped = s_pedsh, spd = s_spdsh, ksi = s_ksish, points = observed)
write.csv(top5, "outputs/tables/site_replay_picks.csv", row.names = FALSE)

curve <- picks %>% group_by(period, method, position) %>% summarise(points = sum(observed), .groups = "drop") %>%
  arrange(period, method, position) %>% group_by(period, method) %>% mutate(cumulative = cumsum(points)) %>%
  group_by(period, position) %>% mutate(share_of_hindsight = cumulative / cumulative[method == "hindsight"]) %>% ungroup()
write.csv(curve, "outputs/tables/site_replay_curve.csv", row.names = FALSE)

cat("\n== Points caught by capacity (school-hour 5/3/1 points at the selected sites) ==\n")
print(as.data.frame(summary_tab %>% select(period, sites_per_year, method, points, share_of_hindsight) %>%
  mutate(share_of_hindsight = round(share_of_hindsight, 3)) %>%
  pivot_wider(names_from = method, values_from = c(points, share_of_hindsight))))
cat("\n== Five sites a year, year by year ==\n")
print(as.data.frame(replay %>% filter(sites_per_year == 5) %>% select(year, method, points) %>%
  pivot_wider(names_from = method, values_from = points) %>% arrange(year)))

# ---- figures -----------------------------------------------------------------
COL <- c(forecast = "#2a78d6", both_high = "#eb6834", history = "grey45", all_hours = "#8fb7e8")
LAB <- c(forecast = "School-hour forecast", both_high = "Both high", history = "Five-year history (city formula)",
         all_hours = "All-hours forecast")
base <- theme_minimal(base_size = 11) +
  theme(plot.title = element_text(face = "bold"), plot.subtitle = element_text(size = 9, colour = "grey30"),
        panel.grid.minor = element_blank(), legend.position = "top", legend.title = element_blank(),
        plot.background = element_rect(fill = "white", colour = NA))

fc <- curve %>% filter(method != "hindsight") %>%
  mutate(period = factor(period, c("rolling", "holdout"), c("2020-2022, refit each year", "2023-2025 hold-out")),
         method = factor(method, names(LAB)))
g <- ggplot(fc, aes(position, share_of_hindsight, colour = method)) +
  geom_vline(xintercept = c(5, 18, 91), colour = "grey80") +
  geom_line(linewidth = .8) + facet_wrap(~period, nrow = 1) +
  scale_x_log10(breaks = c(1, 5, 18, 91, 183)) + scale_y_continuous(labels = scales::percent, limits = c(0, NA)) +
  scale_colour_manual(values = COL, labels = LAB) +
  labs(title = "The forecast pulls ahead as the list gets longer",
       subtitle = "School-hour points caught at the selected sites, as a share of what the year's own crashes would have picked. Grey lines mark 5, 18 and 91 sites.",
       x = "Sites picked per year (log scale)", y = "Share of the best possible") + base
ggsave("figures/site_replay.png", g, width = 10, height = 4.4, dpi = 150)

f5 <- replay %>% filter(sites_per_year == 5, method %in% c("forecast", "both_high", "history")) %>%
  mutate(method = factor(method, names(LAB)))
g <- ggplot(f5, aes(points, factor(year), colour = method)) +
  geom_point(size = 3, position = position_dodge(width = .5)) +
  scale_colour_manual(values = COL, labels = LAB) +
  labs(title = "Five sites a year: no method wins every year",
       subtitle = "School-hour points caught at five sites. 2020-2022 refit each year; 2023-2025 hold-out.",
       x = "Points (5 x KSI + 3 x pedestrian + 1 x speeding-related)", y = NULL) + base
ggsave("figures/five_sites_by_year.png", g, width = 8, height = 4.2, dpi = 150)
