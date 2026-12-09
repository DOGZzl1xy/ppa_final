# Which five Philadelphia school streets deserve a closer look in 2026?

**MUSA 5080 Final Challenge · Fall 2026**

Each year the city could use a forecast to select five school streets for a safety review. Our three Poisson models estimate reported pedestrian, speeding-related and fatal or serious-injury crashes at 1,826 campus–street pairs. We combine those expected counts into a score and keep one street per campus, skipping overlapping segments on the same street. Sites can return in later years.

**Open the [offline dashboard](dashboard/index.html)** in a browser after cloning or downloading the HTML file. GitHub's code view displays the source. No network connection, tile service or API key is needed to present it.

- **Forecast** maps the 2026 shortlist. Select a marker, search all school streets or compare alternative weights and scores per 1,000 feet.
- **Backtest** compares five annual picks with historical benchmarks for 2023–25. The forecast and five-year all-hours history both identified 14 of 15 high-risk street-years. The forecast found 46 of 54 in the broader top 1%, compared with 42 for all-hours history.
- **Equity** shows which areas face more missed risks or false alarms at the broader top 5% cutoff.

The five places are candidates for review. The current [city ordinance](https://codelibrary.amlegal.com/codes/philadelphia/latest/philadelphia_pa/0-0-0-286383) names seven specific school-zone segments and permits up to five active at once. The citywide screen does not confer eligibility or estimate the effect of installing or removing a camera. Verify school travel times, road limits and recent interventions separately.

[2026 shortlist](outputs/ranking_2026_shortlist.csv) · [Annual selections](outputs/tables/top5_selected.csv) · [Backtest results](outputs/tables/top5_summary.csv) · [Methods](docs/methods_and_decisions.md) · [Assignment checklist](docs/assignment_checklist.md)

## Rebuild from committed data

From the repository root with R 4.4+ and `sf`, `dplyr`, `tidyr`, `pROC`, `spdep`, `ggplot2` and `jsonlite` installed, run

```bash
Rscript scripts/run_review.R
```

This runs 07–09 and 11–13 plus checks, leaving the raw-data figures from step 10 intact. To refresh only the HTML after editing `dashboard/template.html`, `style.css` or `app.js`, run `Rscript scripts/13_dashboard.R`. Use `Rscript scripts/check_review.R` to check the generated data. The small district backdrop comes from the same [City Council layer](https://services.arcgis.com/fLeGjb7u4uXqeF9q/arcgis/rest/services/Council_Districts_2024/FeatureServer/0) as step 01. Set `REFRESH_DISTRICTS=1` when running 13 after 01 to refresh it.

For the later Quarto write-up, read the CSVs in `outputs/tables/` and include `dashboard/index.html` as a local resource. Link or embed that file so the report and live demo share a single set of results. The HTML presentation is an interim deliverable.

## Repository layout

```
scripts/     the pipeline, numbered in run order (see below)
dashboard/   editable template, styles, interactions and standalone index.html
data/raw/        downloaded inputs (not in git; recreated by script 01)
data/processed/  cleaned tables the analysis reads (in git, so the report renders without re-downloading)
outputs/         the 2026 ranking and every results table as CSV
figures/         PNG figures for the write-up
docs/            assignment brief, the city's memo, methods and decisions, checklist
```

## Full rebuild with source downloads

Requirements: R 4.4 or newer with `sf`, `dplyr`, `tidyr`, `readr`, `jsonlite`, `tidycensus`, `pROC`, `spdep`, `ggplot2`.

```bash
Rscript scripts/run_all.R
```

The full run takes about two minutes once the data are downloaded (the first download takes a few more). Each script can also be run on its own from the repository root.

Step 06 calls the Census API. Put a key in your `.Renviron` once:

```r
tidycensus::census_api_key("YOUR_KEY", install = TRUE)
```

| Script | What it does | Main output |
|---|---|---|
| `01_download_data.R` | Downloads every input from public ArcGIS services | `data/raw/` |
| `02_clean_crashes.R` | Harmonises four crash files into one table, 2013-2025 | `crashes.rds` |
| `03_build_school_zones.R` | Schools -> campuses -> the streets that front them | `zones.rds` |
| `04_build_campus_panel.R` | Campus x year crash counts (context features) | `panel.rds` |
| `05_build_street_panel.R` | Campus x street x year modelling table | `street_units.rds`, `panel_street.rds` |
| `06_unit_attributes.R` | School type, income group (ACS), pilot and camera labels | `unit_attributes.rds` |
| `07_model.R` | Fits and validates the model | `model_results.rds`, `outputs/tables/` |
| `08_rank_2026.R` | 2026 ranking, shortlist and full-precision scenario checks | `outputs/ranking_2026_*.csv` |
| `09_models_tried.R` | Models tried and dropped | `outputs/tables/models_tried*.csv` |
| `10_figures.R` | Figures | `figures/` |
| `11_equity.R` | Who wins, who loses: allocation and errors by income and school type | `outputs/tables/equity_*.csv` |
| `12_top5.R` | Annual five-site replay with alternative targets, ties and thresholds | `outputs/tables/top5_*.csv` |
| `13_dashboard.R` | Embed map geometry and tables in standalone HTML | `dashboard/index.html` |
| `_selection.R` | Shared campus and road overlap rules | - |
| `_model_spec.R` | The model formula and metrics, shared by 07-09 and 11 | - |

## Data sources

| Data | Source | Used for |
|---|---|---|
| Crashes 2013-2025 (**primary**) | OpenDataPhilly / OTIS, PennDOT crash records | Outcomes and lagged predictors |
| School parcels | OpenDataPhilly (City Planning) | Campuses |
| Street centerlines, speed-limit ranges, signalized intersections | OpenDataPhilly (Streets) | Street units and road predictors |
| SEPTA bus stop ridership, Fall 2019 | SEPTA open data | Predictor: activity on foot |
| ACS 2019-2023 5-year, tract | Census Bureau via `tidycensus` | Income groups for the equity analysis only |
| Speed-camera corridors and the 7 pilot school zones | City of Philadelphia ArcGIS (October 2025) | Labels in the ranking |
| Council districts, neighbourhoods | OpenDataPhilly | Spatial cross-validation, breakdowns |

Exact service URLs are in `scripts/01_download_data.R`.

## Status

The analysis and offline demonstration are ready for team review. The Quarto report, GitHub Pages publication, portfolio links, contributor statement and final pitch remain with the team.
