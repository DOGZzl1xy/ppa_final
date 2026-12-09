# 01_download_data.R
# Downloads every raw input into data/raw/. Re-runnable: skips files that exist.
# Run from the repository root:  Rscript scripts/01_download_data.R

suppressPackageStartupMessages({
  library(sf)
  library(dplyr)
  library(jsonlite)
  library(readr)
})

raw_dir <- "data/raw"
dir.create(raw_dir, recursive = TRUE, showWarnings = FALSE)

PHL    <- "https://services.arcgis.com/fLeGjb7u4uXqeF9q/arcgis/rest/services"
SEPTA  <- "https://services2.arcgis.com/9U43PSoL47wawX5S/arcgis/rest/services"

# ---- helpers ---------------------------------------------------------------

layer_info <- function(layer_url) {
  fromJSON(paste0(layer_url, "?f=json"))
}

# Page through an ArcGIS layer. geometry = TRUE returns sf (EPSG:4326),
# geometry = FALSE returns a plain data frame of attributes.
arcgis_fetch <- function(layer_url, where = "1=1", geometry = TRUE, page = NULL) {
  info <- layer_info(layer_url)
  oid  <- info$fields$name[info$fields$type == "esriFieldTypeOID"][1]
  if (is.null(page)) page <- min(info$maxRecordCount, 2000)
  out <- list(); offset <- 0
  repeat {
    q <- paste0(
      layer_url, "/query?where=", URLencode(where, reserved = TRUE),
      "&outFields=*&orderByFields=", oid,
      "&resultOffset=", offset, "&resultRecordCount=", page
    )
    if (geometry) {
      # fetch the text ourselves: GDAL's own URL handling drops the geometry
      txt <- paste(readLines(paste0(q, "&outSR=4326&f=geojson"), warn = FALSE,
                             encoding = "UTF-8"), collapse = "")
      chunk <- tryCatch(st_read(txt, quiet = TRUE), error = function(e) NULL)
      n <- if (is.null(chunk)) 0 else nrow(chunk)
    } else {
      res   <- fromJSON(paste0(q, "&returnGeometry=false&f=json"))
      chunk <- res$features$attributes
      n     <- if (is.null(chunk)) 0 else nrow(chunk)
    }
    if (n == 0) break
    out[[length(out) + 1]] <- chunk
    offset <- offset + n
    if (n < page) break
  }
  if (geometry) do.call(rbind, out) else bind_rows(out)
}

get_geo <- function(name, layer_url, where = "1=1") {
  f <- file.path(raw_dir, paste0(name, ".gpkg"))
  if (file.exists(f)) { message("skip ", name); return(invisible()) }
  x <- arcgis_fetch(layer_url, where, geometry = TRUE)
  st_write(x, f, quiet = TRUE)
  message(sprintf("%-32s %6d rows", name, nrow(x)))
}

get_tab <- function(name, layer_url, where = "1=1") {
  f <- file.path(raw_dir, paste0(name, ".csv.gz"))
  if (file.exists(f)) { message("skip ", name); return(invisible()) }
  x <- arcgis_fetch(layer_url, where, geometry = FALSE)
  write_csv(x, f)
  message(sprintf("%-32s %6d rows", name, nrow(x)))
}

# ---- 1. PRIMARY: crashes (OTIS / PennDOT), attributes incl. lat/lon --------
# Each published file is a rolling 5-year window. We take every year from the
# most recent vintage that contains it, so each crash appears exactly once.
# (The 2016-2020 file has no crash flags, so 2013-2017 comes from the VZ file.)
# 2013-2016 rows have blank LATITUDE/LONGITUDE text fields, so this file is
# downloaded with its point geometry instead.
get_geo("crash_2013_2017", paste0(PHL, "/GIS_OTIS_COLLISION_CRASH_2013_2017_VZ/FeatureServer/0"))
get_tab("crash_2018",      paste0(PHL, "/collision_crash_2018_2022/FeatureServer/0"), "crash_year = 2018")
# 2020 is taken from the 2019-2023 file: in the 2020-2024 file, time of day is
# blank for 95% of 2020 crashes, which would break any school-hours filter.
get_tab("crash_2019_2020", paste0(PHL, "/collision_crash_2019_2023/FeatureServer/1"), "crash_year IN (2019, 2020)")
get_tab("crash_2021_2025", paste0(PHL, "/collision_crash_2021_2025/FeatureServer/0"))

# ---- 2. Vision Zero High Injury Network ------------------------------------
get_geo("hin_2020", paste0(PHL, "/HIGH_INJURY_NETWORK_2020/FeatureServer/0"))
get_geo("hin_2025", paste0(PHL, "/high_injury_network_2025/FeatureServer/0"))

# ---- 3. Schools ------------------------------------------------------------
get_geo("schools_points",  paste0(PHL, "/Schools/FeatureServer/0"))
get_geo("schools_parcels", paste0(PHL, "/Schools_Parcels/FeatureServer/0"))
get_geo("crossing_guards", paste0(PHL, "/School_Crossing_Guards/FeatureServer/0"))

# The city's own pilot: 7 permitted school zones + corridors (back-test target)
get_geo("ase_school_points", paste0(PHL, "/ASE_October_2025_WFL1/FeatureServer/1"))
get_geo("ase_school_lines",  paste0(PHL, "/ASE_October_2025_WFL1/FeatureServer/2"))

# ---- 4. Street network and controls ----------------------------------------
get_geo("street_centerline",  paste0(PHL, "/Street_Centerline/FeatureServer/0"))
get_geo("street_nodes",       paste0(PHL, "/Street_Nodes/FeatureServer/0"))
get_tab("speed_limits",       paste0(PHL, "/vision_zero_street_limits_generalized/FeatureServer/0"))
get_geo("signals",            paste0(PHL, "/Signalized_Intersections/FeatureServer/0"))

# ---- 5. SEPTA bus stops with weekday boardings -----------------------------
get_geo("septa_bus_2019", paste0(SEPTA, "/Fall_2019_Stop_Summary_(Bus)/FeatureServer/0"))

# ---- 6. Boundaries for fixed effects / spatial CV / equity breakdowns ------
get_geo("council_districts", paste0(PHL, "/Council_Districts_2024/FeatureServer/0"))

nb <- file.path(raw_dir, "neighborhoods.geojson")
if (!file.exists(nb)) {
  download.file(
    "https://raw.githubusercontent.com/opendataphilly/open-geo-data/master/philadelphia-neighborhoods/philadelphia-neighborhoods.geojson",
    nb, mode = "wb", quiet = TRUE
  )
}

message("done")
