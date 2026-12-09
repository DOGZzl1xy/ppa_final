# Which school-zone streets should get Philadelphia's five speed cameras next?

MUSA 5080 Final Challenge, Fall 2026. Primary dataset: **Traffic crashes** (OpenDataPhilly / OTIS).

State law lets Philadelphia run automated speed enforcement in only **five school zones at a time**. In March 2025 the city chose its first sites by counting crashes from the previous five years. This project replaces that backward count with a **forecast**: for every street that fronts a K-12 school, the expected number of pedestrian, speeding-related and killed-or-seriously-injured (KSI) crashes **next year**, combined with the city's own 5 / 3 / 1 weights into one score and ranked.

- **Product:** [`outputs/ranking_2026_shortlist.csv`](outputs/ranking_2026_shortlist.csv), a ranked list of school-zone streets for 2026.
- **Unit:** one school campus x one fronting street (1,826 units, median length 1,655 ft; the legal maximum for a school zone is 1,600 ft).
- **Model:** three Poisson regressions with temporal lags and year fixed effects.
- **Test:** trained on 2016-2022, tested on 2023-2025. Of the 54 street-years the model ranked in the top 1%, 46 were high-risk the following year, against 35 for the city's formula.

Everything a writer needs is in [`docs/methods_and_decisions.md`](docs/methods_and_decisions.md). How the repository maps onto the assignment is in [`docs/assignment_checklist.md`](docs/assignment_checklist.md).

## Repository layout

```
scripts/     the pipeline, numbered in run order (see below)
data/raw/        downloaded inputs (not in git; recreated by script 01)
data/processed/  cleaned tables the analysis reads (in git, so the report renders without re-downloading)
outputs/         the 2026 ranking and every results table as CSV
figures/         PNG figures for the write-up
docs/            assignment brief, the city's memo, methods and decisions, checklist
```

## How to run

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
| `08_rank_2026.R` | The 2026 ranking and shortlist | `outputs/ranking_2026_*.csv` |
| `09_models_tried.R` | Models tried and dropped | `outputs/tables/models_tried*.csv` |
| `10_figures.R` | Figures | `figures/` |
| `11_equity.R` | Who wins, who loses: allocation and errors by income and school type | `outputs/tables/equity_*.csv` |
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

Done: data pipeline, model, validation, 2026 ranking, models tried and dropped, equity analysis, figures and results tables.
Not done yet: Quarto write-up and GitHub Pages site, executive summary, team contribution statement, pitch slides. See the checklist.
