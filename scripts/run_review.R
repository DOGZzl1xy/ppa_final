# Rebuild the analysis from committed inputs, without network
# access or a Census key. Step 10 uses cached map geometry.
dir.create("figures", showWarnings = FALSE)
for (file in c("07_model.R", "08_rank_2026.R", "09_models_tried.R", "10_figures.R", "11_equity.R",
               "12_annual_validation.R", "13_site_replay.R", "check_review.R")) {
  message("Running ", file)
  source(file.path("scripts", file), local = new.env())
}
