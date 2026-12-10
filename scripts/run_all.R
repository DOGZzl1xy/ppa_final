# run_all.R
# Runs the whole pipeline in order, from the repository root:
#   Rscript scripts/run_all.R
# Step 06 needs a Census API key (see README). Everything else needs no credentials.

steps <- c(
  "01_download_data.R",        # raw data -> data/raw/           (skips files already present)
  "02_clean_crashes.R",        # one harmonised crash table, 2013-2025
  "03_build_school_zones.R",   # campuses and the streets that front them
  "04_build_campus_panel.R",   # campus x year crash counts (context features, campus-unit comparison)
  "05_build_street_panel.R",   # campus x street x year panel: the modelling table
  "06_unit_attributes.R",      # school type, income group (ACS), pilot / camera labels
  "07_model.R",                # fit + validate (out-of-time, spatial CV, Moran's I)
  "08_rank_2026.R",            # the product: 2026 ranking and shortlist
  "09_models_tried.R",         # models tried and dropped
  "10_figures.R",              # figures for the write-up
  "11_equity.R",               # who wins, who loses
  "12_annual_validation.R",    # out-of-time errors by year and crash type
  "13_site_replay.R",          # replay five, 18 and 91 picks a year against later crashes
  "check_review.R"             # verify model metrics and 2026 rankings
)
for (s in steps) {
  message("\n==================== ", s, " ====================")
  t0 <- Sys.time()
  source(file.path("scripts", s), local = new.env())
  message(sprintf("-- done in %.0f s", as.numeric(difftime(Sys.time(), t0, units = "secs"))))
}
