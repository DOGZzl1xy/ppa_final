# Next year's school streets

**MUSA 5080 Final Challenge, Fall 2026.** Primary dataset: traffic crashes (OpenDataPhilly / OTIS).

Philadelphia can run speed cameras in five school zones at a time. The city picks them by counting the last five years of school-hour crashes. We forecast next year's school-hour pedestrian, speeding-related and KSI crashes on each of 1,826 streets that front a K-12 school, weight them 5/3/1 as the city does, and turn the result into two lists for 2026:

- a **review list** ordered by the forecast ([`outputs/ranking_2026_shortlist.csv`](outputs/ranking_2026_shortlist.csv)), for the top 18 streets a year;
- **camera candidates** that rank high on both the forecast and the five-year count ([`outputs/camera_candidates_2026.csv`](outputs/camera_candidates_2026.csv)).

The write-up is [`index.qmd`](index.qmd), rendered to [`docs/`](docs/index.html) for GitHub Pages.

## Main results

Three Poisson regressions, trained on 2016-2022 and tested on 2023-2025, reach an AUC of about 0.80 for each school-hour crash type, against 0.72 for the city's formula. To test the decision itself we replayed it: each year every method picks sites under the same rules, and we add up the school-hour points (5 per KSI, 3 per pedestrian, 1 per speeding-related crash) that followed.

| School-hour points, 2020-2025 | 5 sites a year | 18 sites | 91 sites |
|---|---:|---:|---:|
| Five-year count (city formula) | 143 | 325 | 937 |
| School-hour forecast | 128 | 358 | 1,122 |
| Both high (camera rule) | 130 | 377 | 1,084 |

2020-2022 refit each year on earlier years; 2023-2025 is the hold-out. See [`site_replay_summary.csv`](outputs/tables/site_replay_summary.csv). At five sites no method is reliably better; from about ten sites on the forecast is ahead.

## Rebuild

From the repository root with R 4.4 or newer and `sf`, `dplyr`, `tidyr`, `pROC`, `spdep`, `scales`, `ggplot2` (plus `knitr` and `rmarkdown` for the report):

```bash
Rscript scripts/run_review.R   # steps 07-13 and all checks from committed data, no network
quarto render                  # the report, into docs/
```

`Rscript scripts/run_all.R` rebuilds everything from source downloads; step 06 needs a Census API key in `.Renviron` (`tidycensus::census_api_key("YOUR_KEY", install = TRUE)`). `scripts/check_review.R` recomputes the metrics, flags, group totals, the 2026 lists and the site replay from the saved predictions and stops if anything disagrees.

| Script | What it does | Main output |
|---|---|---|
| `01_download_data.R` | Downloads every input from public ArcGIS services | `data/raw/` |
| `02_clean_crashes.R` | Harmonises four crash files into one table, 2013-2025 | `crashes.rds` |
| `03_build_school_zones.R` | Schools -> campuses -> the streets that front them | `zones.rds` |
| `04_build_campus_panel.R` | Campus x year crash counts (context features) | `panel.rds` |
| `05_build_street_panel.R` | Campus x street x year modelling table | `street_units.rds`, `panel_street.rds` |
| `06_unit_attributes.R` | School type, income group (ACS), pilot and camera labels | `unit_attributes.rds` |
| `07_model.R` | Fits and validates three school-hour count models | `model_results.rds`, `outputs/tables/` |
| `08_rank_2026.R` | 2026 review list, camera candidates and weight scenarios | `outputs/ranking_2026_*.csv`, `outputs/camera_candidates_2026.csv` |
| `09_models_tried.R` | Models tried and dropped | `outputs/tables/models_tried*.csv` |
| `10_figures.R` | Figures, including calibration | `figures/` |
| `11_equity.R` | Who wins and who loses, by crash type and on one combined list | `outputs/tables/equity_*.csv` |
| `12_annual_validation.R` | Errors by year, fixed and refit | `outputs/tables/annual_validation.csv` |
| `13_site_replay.R` | Replays 5, 18 and 91 picks a year against later crashes | `outputs/tables/site_replay*.csv` |
| `_model_spec.R`, `_selection.R` | Shared model formula, metrics, weights and site rules | - |

## Repository layout

```
scripts/         the pipeline, numbered in run order
data/raw/        downloaded inputs (not in git; recreated by script 01)
data/processed/  cleaned tables the analysis reads (in git, so the report renders without downloading)
outputs/         the 2026 lists and every results table as CSV
figures/         PNG figures used in the report
index.qmd        the write-up; _quarto.yml renders it into docs/
docs/            the rendered site for GitHub Pages
reference/       assignment brief, the city's memo, methods notes, checklist
```

## Data sources

| Data | Source | Used for |
|---|---|---|
| Crashes 2013-2025 (**primary**) | OpenDataPhilly / OTIS, PennDOT crash records | Outcomes and lagged predictors |
| School parcels | OpenDataPhilly (City Planning) | Campuses |
| Street centerlines, speed-limit ranges, signalized intersections | OpenDataPhilly (Streets) | Street units and road predictors |
| SEPTA bus stop ridership, Fall 2019 | SEPTA open data | Predictor: activity on foot |
| ACS 2019-2023 5-year, tract | Census Bureau via `tidycensus` | Income groups for the equity analysis only |
| Speed-camera corridors and the 7 pilot school zones | City of Philadelphia ArcGIS (October 2025) | Labels in the lists |
| Council districts, neighbourhoods | OpenDataPhilly | Spatial cross-validation, breakdowns |

Exact service URLs are in `scripts/01_download_data.R`.

## Still to do

Three rows of the team contribution table in `index.qmd` (Chenyan, Xuanyu and Terry), GitHub Pages (Settings > Pages > deploy from `/docs`), links from each member's portfolio, and the pitch.
