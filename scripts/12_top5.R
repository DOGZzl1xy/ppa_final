# Compare methods on the same observed school-hour outcomes after de-duplication.
# The primary replay fixes coefficients at 2022. A second replay refits annually.
suppressPackageStartupMessages({library(dplyr); library(sf)})
source("scripts/_model_spec.R")
source("scripts/_selection.R")
dir.create("outputs/tables", recursive = TRUE, showWarnings = FALSE)
panel <- readRDS("data/processed/panel_street.rds")
conflicts <- street_conflicts(readRDS("data/processed/street_units.rds"))
methods <- c(school_model = "p_score", all_hours_model = "p_all",
             history_school = "city_like", history_all = "back5",
             school_drop_2020_21 = "drop_school", all_drop_2020_21 = "drop_all")
year_data <- function(y, end) {
  stopifnot(end < y)
  tr <- filter(panel, between(year, 2016, end)) %>% mutate(yr = factor(year))
  d <- filter(panel, year == y) %>% mutate(yr = factor(end, levels = levels(tr$yr)))
  te <- compare_windows(tr, d)
  reduced <- compare_windows(filter(tr, !year %in% 2020:2021), d)
  te$drop_school <- reduced$p_score
  te$drop_all <- reduced$p_all
  te
}
pick <- function(d, method_id, reverse = FALSE) {
  metric <- methods[[method_id]]
  selected <- choose_sites(d, d[[metric]], conflicts, if (reverse) 5L else 91L, reverse)
  stopifnot(!anyDuplicated(selected$campus_id))
  selected %>% transmute(year, method = method_id, position = row_number(), unit_id, campus_id,
    school = campus_name, street = stname, ranking_value = .data[[metric]],
    school_score = score, school_event = event, all_hours_score = all_score,
    ped = s_pedsh, spd = s_spdsh, ksi = s_ksish)
}
run_year <- function(y) {
  fixed <- year_data(y, 2022)
  rolling <- if (y == 2023) fixed else year_data(y, y - 1L)
  get_picks <- function(d, reverse = FALSE) bind_rows(lapply(names(methods), function(m) pick(d, m, reverse)))
  bind_rows(fixed = get_picks(fixed), annual_refit = get_picks(rolling),
            reverse_ties = get_picks(fixed, TRUE), .id = "fit")
}
picks <- bind_rows(lapply(2023:2025, run_year))
top5 <- filter(picks, position <= 5L)
write.csv(filter(top5, fit == "fixed"), "outputs/tables/top5_selected.csv", row.names = FALSE)
summ <- function(d) summarise(d, n = n(), events = sum(school_event),
  event_share = mean(school_event), mean_school_score = mean(school_score),
  school_points = sum(school_score), ped = sum(ped), spd = sum(spd), ksi = sum(ksi),
  school_ge_3 = sum(school_score >= 3), school_ge_5 = sum(school_score >= 5),
  school_ge_8 = sum(school_score >= 8), school_ge_11 = sum(school_score >= 11),
  all_hours_ge_8 = sum(all_hours_score >= 8), .groups = "drop")
summaries <- function(d) bind_rows(
  d %>% group_by(fit, method, year) %>% summ() %>% mutate(year = as.character(year)),
  d %>% group_by(fit, method) %>% summ() %>% mutate(year = "2023-2025"))
sizes <- bind_rows(lapply(c(5, 18, 91), function(k) {
  picks %>% filter(position <= k, fit != "reverse_ties") %>% summaries() %>%
    mutate(sites_per_year = k, .before = 1)
}))
write.csv(sizes, "outputs/tables/replay_by_capacity.csv", row.names = FALSE)
tie <- summaries(filter(top5, fit == "reverse_ties")) %>%
  select(method, year, reverse_events = events, reverse_mean_school_score = mean_school_score)
results <- sizes %>% filter(sites_per_year == 5, fit == "fixed") %>%
  left_join(tie, by = c("method", "year")) %>% arrange(method, year)
write.csv(results, "outputs/tables/top5_summary.csv", row.names = FALSE)
print(as.data.frame(filter(results, year == "2023-2025")))

# Compare observed school-hour scores on common axes and display denominators.
fig <- sizes %>% filter(fit == "fixed", year == "2023-2025", !grepl("drop",method)) %>%
  mutate(method = factor(method, levels = c("history_all", "history_school", "all_hours_model", "school_model"),
                         labels = c("All-hours history", "School-hour history", "All-hours model", "School-hour model")),
         slots = factor(sites_per_year, levels = c(5,18,91), labels = c("5 sites per year","18 sites per year","91 sites per year")))
suppressPackageStartupMessages(library(ggplot2))
g <- ggplot(fig, aes(mean_school_score, method)) +
  geom_col(aes(fill = method == "School-hour model"), width = .62, show.legend = FALSE) +
  geom_text(aes(label = sprintf("%.2f", mean_school_score)), hjust = -.12, size = 3.4) +
  scale_fill_manual(values = c("TRUE" = "#1264a3", "FALSE" = "#a1b5be")) +
  scale_x_continuous(expand = expansion(mult = c(0,.19))) + facet_wrap(~slots, nrow = 1) +
  labs(title = "School-hour crash burden at selected sites",
       subtitle = "Mean observed points per selection, 2023-2025. Each method uses the same campus and street overlap rules.",
       x = "Mean school-hour score", y = NULL,
       caption = "Five annual picks give 15 observations across three years. Schools can recur. History uses the previous five years.") +
  theme_minimal(base_size = 11) +
  theme(plot.title = element_text(face="bold"), panel.grid.major.y = element_blank(),
        panel.grid.minor = element_blank(), plot.background = element_rect(fill = "white", colour = NA))
dir.create("figures", showWarnings = FALSE)
ggsave("figures/selection_comparison.png", g, width = 10.5, height = 4, dpi = 150)
