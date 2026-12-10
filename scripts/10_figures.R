# 10_figures.R
# Figures for the write-up. Output: figures/*.png
#   unit_definition.png   - how one school becomes several street units
#   crash_trends.png      - citywide crash counts by year (reporting breaks)
#   roc_by_outcome.png   - event discrimination for each crash type
#   error_map.png         - where the forecast was wrong
#   moran_scatter.png     - Moran scatterplot of test errors

suppressPackageStartupMessages({
  library(dplyr)
  library(tidyr)
  library(sf)
  library(spdep)
  library(ggplot2)
})
sf_use_s2(FALSE)
dir.create("figures", showWarnings = FALSE)

units   <- readRDS("data/processed/street_units.rds")
zones   <- readRDS("data/processed/zones.rds")
crashes <- readRDS("data/processed/crashes.rds")
res     <- readRDS("data/processed/model_results.rds")

BLUE <- "#2a78d6"; RED <- "#e34a3b"; GREY <- "grey35"
base <- theme_minimal(base_size = 11) +
  theme(plot.title = element_text(face = "bold"), plot.subtitle = element_text(size = 9, colour = "grey30"),
        panel.grid.minor = element_blank(), plot.background = element_rect(fill = "white", colour = NA))

# ---- 1. unit definition (example: Stetson Middle School) ---------------------
ex  <- zones$campus %>% filter(grepl("STETSON", campus_name)) %>% slice(1)
b8  <- zones$buf800 %>% filter(campus_id == ex$campus_id)
bb  <- st_bbox(st_buffer(ex, 1150))
# Cache only the geometry needed for these two static maps, so that the
# model-only rebuild can reproduce all figures without downloading raw layers.
cache <- "data/processed/figure_context.rds"
if (!file.exists(cache) || (file.exists("data/raw/street_centerline.gpkg") &&
                            file.exists("data/raw/council_districts.gpkg"))) {
  read_layer <- function(name, fallback) {
    src <- paste0("data/raw/", name, ".gpkg")
    if (!file.exists(src)) src <- paste0("data/raw/", fallback, ".geojson")
    st_geometry(st_transform(st_read(src, quiet = TRUE), 2272))
  }
  cl <- st_crop(read_layer("street_centerline", "stetson_context"), bb)
  city <- read_layer("council_districts", "council_districts")
  stopifnot(length(city) == 10, length(cl) > 0)
  saveRDS(list(streets = cl, districts = city), cache)
}
context <- readRDS(cache)
cl <- st_sf(geometry = context$streets)
city <- st_sf(geometry = context$districts)
crashes <- filter(crashes, weekday, school_month, !is.na(hour), hour >= 7, hour <= 15)
uu  <- units %>% filter(campus_id == ex$campus_id) %>%
  mutate(lab = sprintf("%s (%s ft)", stname, format(round(street_ft), big.mark = ",")))
cz  <- crashes %>% filter(year %in% 2021:2025) %>% st_filter(st_as_sfc(bb))
inz <- lengths(st_intersects(cz, st_buffer(uu, 50))) > 0
pal <- c("#2a78d6", "#eb6834", "#1baf7a", "#eda100", "#e87ad8", "#7b61c4")
g <- ggplot() +
  geom_sf(data = cl, colour = "grey78", linewidth = .5) +
  geom_sf(data = b8, fill = NA, colour = "grey35", linetype = "22", linewidth = .5) +
  geom_sf(data = st_buffer(uu, 50), aes(fill = lab), colour = NA, alpha = .28, show.legend = FALSE) +
  geom_sf(data = uu, aes(colour = lab), linewidth = 1.5) +
  geom_sf(data = st_buffer(ex, 100), fill = NA, colour = "black", linetype = "13", linewidth = .4) +
  geom_sf(data = ex, fill = "grey20", colour = "black") +
  geom_sf(data = cz[!inz, ], colour = "grey55", size = .9) +
  geom_sf(data = cz[inz, ], colour = "black", fill = "white", size = 1.7, shape = 21, stroke = .6) +
  scale_colour_manual(values = pal, name = "Street units (one row each in the model)") +
  scale_fill_manual(values = pal) +
  coord_sf(xlim = bb[c(1, 3)], ylim = bb[c(2, 4)], expand = FALSE, datum = NA) +
  labs(title = "How one school becomes several street units",
       subtitle = paste0(ex$campus_name, "\nDark block = school parcel. Dotted = 100 ft (a street inside it \"fronts\" the school). Dashed = 800 ft reach.\n",
                         "Shaded band = 50 ft crash-counting zone. Ringed points = school-hour crashes inside it (2021-2025)."),
       caption = "Data: OpenDataPhilly street centerlines, school parcels, crashes") +
  theme_void(base_size = 11) +
  theme(legend.position = "bottom", legend.direction = "vertical", plot.title = element_text(face = "bold", size = 14),
        plot.subtitle = element_text(size = 9, colour = "grey25", lineheight = 1.15),
        plot.background = element_rect(fill = "white", colour = NA), plot.margin = margin(10, 10, 10, 10))
ggsave("figures/unit_definition.png", g, width = 7.5, height = 9, dpi = 150)

# ---- 2. citywide trends ------------------------------------------------------
tr <- crashes %>% st_drop_geometry() %>% group_by(year) %>%
  summarise(`All reported school-hour crashes` = n(), `Pedestrian` = sum(ped), `Speeding-related` = sum(speeding_related),
            `Killed or seriously injured (KSI)` = sum(ksi), .groups = "drop") %>%
  pivot_longer(-year)
g <- ggplot(tr, aes(year, value)) + geom_line(colour = BLUE, linewidth = .9) + geom_point(colour = BLUE, size = 1.6) +
  facet_wrap(~name, scales = "free_y") + scale_x_continuous(breaks = seq(2013, 2025, 3)) + expand_limits(y = 0) +
  labs(title = "Reported crashes during school hours across Philadelphia",
       subtitle = "Weekdays from 7 am to before 4 pm, excluding July and August. Includes roads beyond school frontages.",
       x = NULL, y = "Crashes per year") + base
ggsave("figures/crash_trends.png", g, width = 8, height = 5.5, dpi = 150)

# ---- 3. Discrimination for the presence of each crash type -------------------
source("scripts/_model_spec.R")
roc_data <- bind_rows(lapply(OUTCOMES, function(o) {
  z <- filter(res$test, outcome == o)
  r <- pROC::roc(z$event, z$predicted, quiet = TRUE, direction = "<")
  tibble(fpr = 1 - r$specificities, tpr = r$sensitivities,
         panel = sprintf("%s   |   AUC %.3f", OUTCOME_NAMES[o], as.numeric(r$auc)))
}))
g <- ggplot(roc_data, aes(fpr, tpr)) +
  geom_abline(slope = 1, intercept = 0, colour = "grey60", linetype = "22") +
  geom_path(colour = BLUE, linewidth = .85) + facet_wrap(~panel, nrow = 1) +
  coord_equal() + labs(title = "Which streets will see a school-hour crash?",
    subtitle = "Each curve uses the predicted count for one crash type, 2023–2025. The dashed line shows chance discrimination.",
    x = "False positive rate (1 − specificity)", y = "True positive rate (sensitivity)") + base
ggsave("figures/roc_by_outcome.png", g, width = 11, height = 4.5, dpi = 150)

# ---- 4. Annual mean residuals in crashes per street --------------------------
err <- res$error_by_unit %>% arrange(outcome, unit_id) %>% group_by(outcome) %>%
  mutate(lag_error = lag.listw(res$moran_weights, error)) %>% ungroup() %>%
  left_join(res$moran, by = "outcome") %>%
  mutate(panel = sprintf("%s   |   I = %.3f", OUTCOME_NAMES[outcome], morans_I))
xy <- st_geometry(suppressWarnings(st_centroid(units)))[match(err$unit_id, units$unit_id)]
P <- st_sf(err, geometry = xy) %>% arrange(abs(error))
g <- ggplot() + geom_sf(data = city, fill = "grey96", colour = "grey70", linewidth = .25) +
  geom_sf(data = P, aes(colour = error), size = .72) + facet_wrap(~panel, nrow = 1) +
  scale_colour_gradient2(low = BLUE, mid = "grey86", high = RED, midpoint = 0,
    limits = c(-.5,.5), oob = scales::squish, breaks = c(-.5, 0, .5),
    labels = c("−0.5 or less", "0", "+0.5 or more"), name = "Crashes per year") +
  labs(title = "Where did the forecast miss?", subtitle = "Average observed minus predicted school-hour crashes, 2023–2025. Red indicates underprediction and blue overprediction.") +
  theme_void(base_size = 11) + theme(plot.title = element_text(face = "bold"),
    plot.subtitle = element_text(size = 9), legend.position = "bottom",
    plot.background = element_rect(fill = "white", colour = NA))
ggsave("figures/error_map.png", g, width = 11, height = 5.4, dpi = 150)

g <- ggplot(err, aes(error, lag_error)) + geom_hline(yintercept = 0, colour = "grey70") +
  geom_vline(xintercept = 0, colour = "grey70") +
  geom_point(alpha = .32, size = .85, colour = "grey25") +
  geom_smooth(method = "lm", se = FALSE, colour = RED, linewidth = .75, formula = y ~ x) +
  facet_wrap(~panel, nrow = 1, scales = "free") +
  labs(title = "Spatial clustering of school-hour forecast errors",
       subtitle = "Mean annual errors, 2023–2025. Each street is paired with its five nearest non-overlapping neighbours. Panel scales vary.",
       x = "Observed minus predicted crashes", y = "Mean error of neighbours") + base
ggsave("figures/moran_scatter.png", g, width = 11, height = 4.3, dpi = 150)

# ---- 6. Calibration of the combined score -------------------------------------
cal <- res$test %>% select(unit_id, year, outcome, actual, predicted) %>%
  pivot_wider(names_from = outcome, values_from = c(actual, predicted)) %>%
  mutate(pred = weighted(predicted_ksi, predicted_ped, predicted_spd), obs = weighted(actual_ksi, actual_ped, actual_spd),
         decile = ntile(pred, 10)) %>%
  group_by(decile) %>% summarise(n = n(), predicted = mean(pred), observed = mean(obs), .groups = "drop")
write.csv(cal, "outputs/tables/calibration_score.csv", row.names = FALSE)
g <- ggplot(cal, aes(predicted, observed)) +
  geom_abline(slope = 1, intercept = 0, colour = "grey60", linetype = "22") +
  geom_line(colour = BLUE, linewidth = .7) + geom_point(colour = BLUE, size = 2.4) +
  coord_equal(xlim = c(0, max(cal$predicted, cal$observed) * 1.05), ylim = c(0, max(cal$predicted, cal$observed) * 1.05)) +
  labs(title = "Predicted and observed school-hour scores agree",
       subtitle = "Street-years in 2023-2025 grouped into ten equal bins by forecast. Score = 5 x KSI + 3 x pedestrian + 1 x speeding-related.",
       x = "Mean forecast score", y = "Mean observed score") + base
ggsave("figures/calibration.png", g, width = 6.2, height = 5.6, dpi = 150)
