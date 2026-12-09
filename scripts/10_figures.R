# 10_figures.R
# Figures for the write-up. Output: figures/*.png
#   unit_definition.png   - how one school becomes several street units
#   crash_trends.png      - citywide crash counts by year (reporting breaks)
#   calibration.png       - predicted vs actual score by decile
#   ranking_test.png      - high-risk streets found in the top 1% / 5% of each ranking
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
cl  <- st_read("data/raw/street_centerline.gpkg", quiet = TRUE) %>% st_transform(2272) %>% st_crop(bb)
uu  <- units %>% filter(campus_id == ex$campus_id) %>%
  mutate(lab = sprintf("%s (%s ft)", stname, format(round(street_ft), big.mark = ",")))
cz  <- crashes %>% filter(year %in% 2021:2025) %>% st_crop(bb)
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
                         "Shaded band = 50 ft crash-counting zone. Ringed points = 2021-2025 crashes counted; grey = not counted."),
       caption = "Data: OpenDataPhilly street centerlines, school parcels, crashes") +
  theme_void(base_size = 11) +
  theme(legend.position = "bottom", legend.direction = "vertical", plot.title = element_text(face = "bold", size = 14),
        plot.subtitle = element_text(size = 9, colour = "grey25", lineheight = 1.15),
        plot.background = element_rect(fill = "white", colour = NA), plot.margin = margin(10, 10, 10, 10))
ggsave("figures/unit_definition.png", g, width = 7.5, height = 9, dpi = 150)

# ---- 2. citywide trends ------------------------------------------------------
tr <- crashes %>% st_drop_geometry() %>% group_by(year) %>%
  summarise(`All reported crashes` = n(), `Pedestrian` = sum(ped), `Speeding-related` = sum(speeding_related),
            `Killed or seriously injured (KSI)` = sum(ksi), .groups = "drop") %>%
  pivot_longer(-year)
g <- ggplot(tr, aes(year, value)) + geom_line(colour = BLUE, linewidth = .9) + geom_point(colour = BLUE, size = 1.6) +
  facet_wrap(~name, scales = "free_y") + scale_x_continuous(breaks = seq(2013, 2025, 3)) + expand_limits(y = 0) +
  labs(title = "Citywide crash counts moved in steps, not just during the pandemic",
       subtitle = "KSI jumps in 2019; pedestrian crashes fall in 2020 and stay down; total reported crashes keep falling.\nThe model absorbs these citywide shifts with year fixed effects.",
       x = NULL, y = "Crashes per year") + base
ggsave("figures/crash_trends.png", g, width = 8, height = 5.5, dpi = 150)

# ---- 3. calibration ----------------------------------------------------------
g <- ggplot(res$calibration, aes(predicted, actual)) +
  geom_abline(slope = 1, intercept = 0, colour = "grey60", linetype = "22") +
  geom_point(colour = BLUE, size = 2.5) +
  labs(title = "Predicted and actual scores line up", subtitle = "Test years 2023-2025. Each point is one tenth of all street-years, grouped by predicted score.\nDashed line = perfect agreement.",
       x = "Mean predicted score", y = "Mean actual score") + base
ggsave("figures/calibration.png", g, width = 6, height = 5, dpi = 150)

# ---- 4. ranking test ---------------------------------------------------------
rt <- bind_rows(lapply(names(res$compare), function(nm) {
  m <- res$compare[[nm]]
  tibble(set = ifelse(nm == "top_1pct", "Top 1% of the ranking", "Top 5% of the ranking"), method = rownames(m), precision = m[, "precision"],
         lab = sprintf("%d of %d", m[, "TP"], m[, "TP"] + m[, "FP"]))
})) %>% mutate(method = factor(method, levels = rev(rownames(res$compare[[1]]))))
g <- ggplot(rt, aes(precision, method)) + geom_col(aes(fill = method == "forecast (this model)"), width = .6, show.legend = FALSE) +
  geom_text(aes(label = lab), hjust = -0.1, size = 3.3) + facet_wrap(~set) +
  scale_fill_manual(values = c(`TRUE` = BLUE, `FALSE` = "grey70")) +
  scale_x_continuous(labels = function(x) paste0(round(100 * x), "%"), limits = c(0, 1.08), breaks = seq(0, 1, .25)) +
  labs(title = "How many top-ranked streets were high-risk the next year?",
       subtitle = "Test years 2023-2025. High-risk = actual score of 8 or more. Labels: high-risk street-years / street-years ranked.",
       x = "Share that were high-risk", y = NULL) + base
ggsave("figures/ranking_test.png", g, width = 9, height = 3.8, dpi = 150)

# ---- 5. error map and Moran scatterplot --------------------------------------
err  <- res$error_by_unit
U    <- units[match(err$unit_id, units$unit_id), ]
city <- st_read("data/raw/council_districts.gpkg", quiet = TRUE) %>% st_transform(2272)
P <- st_sf(err, geometry = st_geometry(suppressWarnings(st_centroid(U)))) %>%
  mutate(ec = pmax(pmin(e_score, 4), -4)) %>% arrange(abs(e_score))
g <- ggplot() + geom_sf(data = city, fill = "grey96", colour = "grey70", linewidth = .3) + geom_sf(data = P, aes(colour = ec), size = 1.1) +
  scale_colour_gradient2(low = BLUE, mid = "grey88", high = RED, midpoint = 0, limits = c(-4, 4), breaks = c(-4, -2, 0, 2, 4),
                         labels = c("-4 or less", "-2", "0", "+2", "+4 or more"), name = "Actual minus\npredicted score\n(per year)") +
  labs(title = "Where the forecast was wrong, 2023-2025", subtitle = "One dot per street unit. Red = more crashes than predicted, blue = fewer.") +
  theme_void(base_size = 11) +
  theme(plot.title = element_text(face = "bold"), plot.subtitle = element_text(size = 9, colour = "grey30"),
        legend.position = c(.85, .25), plot.background = element_rect(fill = "white", colour = NA))
ggsave("figures/error_map.png", g, width = 7, height = 7.5, dpi = 150)

err$lag_e <- lag.listw(res$moran_weights, err$e_score)
I <- res$moran$morans_I[res$moran$variable == "error_score"]
g <- ggplot(err, aes(e_score, lag_e)) + geom_hline(yintercept = 0, colour = "grey60") + geom_vline(xintercept = 0, colour = "grey60") +
  geom_point(alpha = .35, size = 1, colour = "grey25") + geom_smooth(method = "lm", se = FALSE, colour = RED, linewidth = .8, formula = y ~ x) +
  labs(title = sprintf("Moran scatterplot of forecast errors: I = %.3f", I),
       subtitle = "Each point is a street. Neighbours = its 5 nearest streets that share no crashes with it.\nA flat line means errors are not clustered in space.",
       x = "This street's error (actual minus predicted score)", y = "Average error of its neighbours") + base
ggsave("figures/moran_scatter.png", g, width = 6.5, height = 5.5, dpi = 150)

message("figures written: ", paste(list.files("figures"), collapse = ", "))
