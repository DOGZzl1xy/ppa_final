# One offline file. Rebuild with Rscript scripts/13_dashboard.R after 08 and 12.
suppressPackageStartupMessages({library(sf); library(jsonlite)})
csv <- function(name) read.csv(paste0("outputs/tables/", name, ".csv"), stringsAsFactors = FALSE)
units <- readRDS("data/processed/street_units.rds")
r <- read.csv("outputs/ranking_2026_all_streets.csv")
sl <- read.csv("outputs/ranking_2026_shortlist.csv")
r$shortlist <- match(r$unit_id, sl$unit_id)
units <- units[match(r$unit_id, units$unit_id), ]
stopifnot(!anyNA(units$unit_id), identical(units$unit_id, r$unit_id), st_crs(units)$epsg == 2272)
# Cache the same City Council 2024 districts used by script 01 for offline rebuilds.
# To refresh the backdrop set REFRESH_DISTRICTS=1 after step 01.
cache <- "data/processed/dashboard_districts.geojson"
if (!file.exists(cache) || Sys.getenv("REFRESH_DISTRICTS") == "1") {
  src <- "data/raw/council_districts.gpkg"
  if (!file.exists(src)) src <- "data/raw/council_dashboard.geojson"
  city <- st_transform(st_read(src, quiet = TRUE), 2272)
  names(city) <- tolower(names(city))
  stopifnot(nrow(city) == 10, "district" %in% names(city))
  city <- st_simplify(city["district"], dTolerance = 70, preserveTopology = TRUE)
  st_write(st_transform(city, 4326), cache, delete_dsn = file.exists(cache),
           layer_options = "COORDINATE_PRECISION=6", quiet = TRUE)
}
city <- st_transform(st_read(cache, quiet = TRUE), 2272)
bb <- st_bbox(city)
scale <- 1000 / max(diff(bb[c(1,3)]), diff(bb[c(2,4)]))
xy <- function(m) round(cbind((m[,1]-mean(bb[c(1,3)]))*scale + 500,
                               (mean(bb[c(2,4)])-m[,2])*scale + 500), 1)
path <- function(g) {
  if (!is.matrix(g)) return(paste(vapply(g, path, ""), collapse = " "))
  p <- xy(g)
  paste0("M", paste(p[,1], p[,2], collapse = " "))
}
roads <- st_geometry(st_simplify(units, dTolerance = 12))
r$path <- vapply(roads, path, "")
# Anchor each marker on the actual centerline, close to the unit centroid.
centres <- st_coordinates(st_centroid(st_geometry(units)))
points <- t(vapply(seq_along(roads), function(i) {
  a <- st_coordinates(roads[[i]])[,1:2,drop = FALSE]
  a[which.min(rowSums(sweep(a, 2, centres[i, ])^2)), ]
}, numeric(2)))
r$x <- xy(points)[,1]; r$y <- xy(points)[,2]
sc <- csv("forecast_scenarios")
stopifnot(identical(sc$unit_id[1:5], head(sl$unit_id,5)), all(sc$unit_id %in% r$unit_id))
eq <- csv("equity_errors_by_group")
e <- eq[eq$dimension %in% c("Low income", "Middle income", "High income"), ]
stopifnot(nrow(e) == 3)
data <- list(roads = r, districts = unname(vapply(st_geometry(city), path, "")),
             mile = 5280 * scale, variants = sc, overlap = csv("forecast_overlap"),
             test = csv("top5_summary"), equity = e, ranking = csv("ranking_test_top_1pct"))
payload <- toJSON(data, digits = 6, na = "null", auto_unbox = TRUE)
payload <- gsub("<", "\\u003c", payload, fixed = TRUE)
read_text <- function(f) paste(readLines(f, encoding = "UTF-8", warn = FALSE), collapse = "\n")
html <- read_text("dashboard/template.html")
inject <- function(x, token, val) {
  halves <- strsplit(x, token, fixed = TRUE)[[1]]
  stopifnot(length(halves) == 2)
  paste0(halves[1], val, halves[2])
}
html <- inject(html, "@@STYLE@@", read_text("dashboard/style.css"))
html <- inject(html, "@@APP@@", read_text("dashboard/app.js"))
html <- inject(html, "@@DATA@@", payload)
writeLines(enc2utf8(html), "dashboard/index.html", useBytes = TRUE)
cat("Built dashboard/index.html for",nrow(r),"street units.\n")
