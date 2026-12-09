# 03_build_school_zones.R
# Builds the unit of analysis: one "school zone" per campus.
#   campus   = schools sharing the same parcel (co-located schools are one unit)
#   corridor = the streets that front the parcel, followed out to 800 ft from
#              the parcel (approximates the city's 800 ft school-zone corridors)
#   zone     = corridor buffered 50 ft (crashes are counted inside this)
#   buf800   = parcel + 800 ft, all streets (robustness unit)
#   ring     = 800-1,600 ft from the parcel (spatial-lag "outer" area)
# Output: data/processed/zones.rds (list of sf layers + road features)

suppressPackageStartupMessages({
  library(sf)
  library(dplyr)
  library(readr)
})
sf_use_s2(FALSE)

FRONT_FT <- 100   # a street "fronts" the campus if it passes within this distance
ZONE_FT  <- 800   # school-zone reach along the fronting streets
CRASH_FT <- 50    # crash-to-centerline tolerance (same as the city memo)

# ---- campuses --------------------------------------------------------------
sp <- st_read("data/raw/schools_parcels.gpkg", quiet = TRUE) %>%
  st_transform(2272) %>% st_make_valid()

n0 <- nrow(sp)
sp <- sp %>%
  filter(!grade_level %in% c("PRE-K/KINDERGARTEN"),          # no K-12 students
         !grepl("VIRTUAL", school_name),                      # no students on site
         !is.na(type_specific))                               # one record with no name and no school type
message(sprintf("schools kept: %d of %d", nrow(sp), n0))

sp$geom_key <- st_as_text(st_geometry(sp))
campus <- sp %>%
  group_by(geom_key) %>%
  summarise(
    campus_name = paste(sort(unique(school_name)), collapse = " / "),
    n_schools   = n(),
    types       = paste(sort(unique(type_specific)), collapse = "/"),
    grades      = paste(sort(unique(grade_level)), collapse = "/"),
    address     = first(street_address),
    .groups = "drop"
  ) %>%
  mutate(campus_id = row_number(),
         # a few schools have no name in the source file: label them by address
         campus_name = ifelse(campus_name == "", paste0("(unnamed) ", address), campus_name)) %>%
  select(campus_id, campus_name, n_schools, types, grades, address)
message("campuses: ", nrow(campus))

# ---- streets ---------------------------------------------------------------
# class 1 = expressway, 2 = major arterial, 3 = minor arterial, 4 = collector,
# 5 = local; higher codes are ramps, driveways, walkways etc.
cl <- st_read("data/raw/street_centerline.gpkg", quiet = TRUE) %>%
  st_transform(2272) %>%
  filter(class %in% 2:5) %>%
  select(seg_id, stname, class, responsibl)

spd <- read_csv("data/raw/speed_limits.csv.gz", show_col_types = FALSE) %>%
  transmute(seg_id, speed_30plus = speed_limit_range %in% c("30 - 35 MPH", "40 - 45 MPH", "50 MPH +")) %>%
  distinct(seg_id, .keep_all = TRUE)
cl <- left_join(cl, spd, by = "seg_id") %>% mutate(speed_30plus = coalesce(speed_30plus, FALSE))

buf800 <- st_buffer(campus, ZONE_FT)

# streets that front each campus
front_names <- st_join(cl, st_buffer(campus["campus_id"], FRONT_FT), join = st_intersects, left = FALSE) %>%
  st_drop_geometry() %>% distinct(campus_id, stname)

# campuses with no street within FRONT_FT: fall back to the nearest street
# campuses set back from the street (no street within FRONT_FT): use the street
# named in the school's address if it runs within 600 ft, otherwise the nearest street
miss <- setdiff(campus$campus_id, front_names$campus_id)
if (length(miss) > 0) {
  strip_dir <- function(x) sub("^(N|S|E|W) ", "", x)
  fb <- lapply(miss, function(id) {
    cm   <- campus[campus$campus_id == id, ]
    addr <- sub("^[0-9]+(-[0-9]+)?[[:space:]]+", "", toupper(cm$address))
    near <- cl[st_is_within_distance(cl, cm, 600, sparse = FALSE)[, 1], ]
    hit  <- unique(near$stname[near$stname == addr | strip_dir(near$stname) == strip_dir(addr)])
    if (length(hit) == 0) hit <- cl$stname[st_nearest_feature(cm, cl)]
    tibble(campus_id = id, stname = hit)
  })
  front_names <- bind_rows(front_names, bind_rows(fb))
  message("campuses set back from the street (address / nearest-street rule): ", length(miss))
}

# all segments of those streets that reach into the 800 ft buffer, clipped to it
segs <- st_join(cl, buf800["campus_id"], join = st_intersects, left = FALSE) %>%
  inner_join(front_names, by = c("campus_id", "stname"))
segs <- suppressWarnings(st_intersection(segs, buf800 %>% select(cid = campus_id))) %>%
  filter(campus_id == cid) %>% select(-cid)
segs$len_ft <- as.numeric(st_length(segs))

road <- segs %>% st_drop_geometry() %>%
  group_by(campus_id) %>%
  summarise(
    corridor_ft    = sum(len_ft),
    n_front_streets = n_distinct(stname),
    arterial_share = sum(len_ft[class %in% 2:3]) / sum(len_ft),
    speed30_share  = sum(len_ft[speed_30plus]) / sum(len_ft),
    state_share    = sum(len_ft[responsibl == "STATE"]) / sum(len_ft),
    best_class     = min(class),
    .groups = "drop"
  )

corridor <- segs %>% group_by(campus_id) %>% summarise(.groups = "drop")
zone <- st_buffer(corridor, CRASH_FT)

# signals and intersections inside the zone
sig <- st_read("data/raw/signals.gpkg", quiet = TRUE) %>% st_transform(2272)
nod <- st_read("data/raw/street_nodes.gpkg", quiet = TRUE) %>% st_transform(2272)
road$n_signals <- lengths(st_intersects(zone, sig))[match(road$campus_id, zone$campus_id)]
road$n_nodes   <- lengths(st_intersects(zone, nod))[match(road$campus_id, zone$campus_id)]

ring <- st_sf(campus_id = campus$campus_id,
              geometry = st_sfc(mapply(function(o, i) st_difference(o, i),
                                       st_geometry(st_buffer(campus, 2 * ZONE_FT)),
                                       st_geometry(buf800), SIMPLIFY = FALSE), crs = 2272))

# boundaries for spatial cross-validation and error breakdowns
cd <- st_read("data/raw/council_districts.gpkg", quiet = TRUE) %>% st_transform(2272) %>% select(council = district)
nb <- st_read("data/raw/neighborhoods.geojson", quiet = TRUE) %>% st_transform(2272)
nb_name <- intersect(c("NAME", "name", "LISTNAME", "MAPNAME"), names(nb))[1]
nb <- nb %>% select(neighborhood = all_of(nb_name))
cen <- suppressWarnings(st_point_on_surface(campus))
campus$council      <- st_join(cen, cd)$council
campus$neighborhood <- st_join(cen, nb)$neighborhood

campus <- left_join(campus, road, by = "campus_id")

saveRDS(list(campus = campus, corridor = corridor, zone = zone, buf800 = buf800, ring = ring, front = front_names),
        "data/processed/zones.rds")

cat("campuses without a corridor:", sum(is.na(campus$corridor_ft)), "\n")
cat("corridor length (ft):\n"); print(round(quantile(campus$corridor_ft, c(0, .1, .25, .5, .75, .9, 1), na.rm = TRUE)))
cat("fronting streets per campus:\n"); print(table(campus$n_front_streets))
cat("arterial share > 0:", mean(campus$arterial_share > 0, na.rm = TRUE), " speed30 share > 0:", mean(campus$speed30_share > 0, na.rm = TRUE), "\n")
cat("campuses per council district:\n"); print(table(campus$council, useNA = "ifany"))
cat("neighborhoods:", n_distinct(campus$neighborhood), " NA:", sum(is.na(campus$neighborhood)), "\n")
