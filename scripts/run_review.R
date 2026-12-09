# Rebuild the analysis and presentation from committed inputs, without network
# access or a Census key. Script 10 uses raw geometries, so leave its PNGs alone.
dir.create("figures", showWarnings = FALSE)
for (file in c("07_model.R", "08_rank_2026.R", "09_models_tried.R", "11_equity.R",
               "12_top5.R", "13_dashboard.R", "check_review.R")) {
  message("Running ", file)
  source(file.path("scripts", file), local = new.env())
}
