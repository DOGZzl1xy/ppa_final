# Which school streets in Philadelphia need attention first?

**MUSA 5080 Final Challenge · Fall 2026**

The [2026 citywide ranking](outputs/ranking_2026_all_streets.csv) helps Philadelphia prioritise traffic safety concerns around 456 school campuses. Each row identifies a school and street, its citywide rank and the three forecasts behind that rank. The [report](docs/index.html#citywide-ranking) lets readers search all 1,826 locations.

We forecast **three school-hour crash counts** for each of Philadelphia's 1,826 campus–street pairs. The models cover pedestrian, speeding-related and fatal or serious-injury (KSI) crashes. We use weekdays from 7 am to before 4 pm, excluding July and August. This approximates school activity. Individual bell schedules, closures and student involvement are unknown.

## How well do the models predict?

We fitted separate Poisson regressions on 2016–22 and tested each on 5,478 street-years in 2023–25. MAE and RMSE measure count errors in crashes per street-year. AUC measures how well each forecast distinguishes streets with at least one crash of that type from those with none.

| Outcome | MAE | RMSE | AUC | Sensitivity at 5% | Specificity at 5% |
|---|---:|---:|---:|---:|---:|
| Pedestrian | 0.154 | 0.308 | 0.801 | 22.9% | 96.7% |
| Speeding-related | 0.047 | 0.157 | 0.803 | 31.2% | 95.7% |
| Fatal or serious injury | 0.042 | 0.150 | 0.799 | 27.4% | 95.5% |

Each diagnostic screen flags the highest 5% of predictions for one outcome each year. Most street-years with a crash fall outside that narrow screen. For example, it identified 110 of 481 street-years with a pedestrian crash. Rare outcomes can have small absolute errors even when many events go undetected.

![ROC curves for three school-hour crash outcomes](figures/roc_by_outcome.png)

[Count errors](outputs/tables/accuracy_by_outcome.csv) · [Confusion matrices](outputs/tables/confusion_by_outcome.csv) · [Annual tests](outputs/tables/annual_validation.csv) · [Spatial validation](outputs/tables/cv_summary.csv) · [Residual Moran's I](outputs/tables/morans_i.csv) · [Group errors](outputs/tables/equity_errors_by_group.csv)

## How the forecast informs review

After validation, we refit through 2025. The ranking combines expected KSI, pedestrian and speeding-related counts using 5/3/1 weights. [Alternative citywide ranks](outputs/tables/citywide_ranks_2026.csv) show how changes to those weights, the time window and street length affect the order.

As one example, a team considering five locations for speed management could take the first five entries after keeping one street per campus and skipping overlapping segments of the same street. These exclusions apply only to the example. Legal eligibility, recent interventions and street conditions require separate review.

[2026 shortlist](outputs/ranking_2026_shortlist.csv) · [All street forecasts](outputs/ranking_2026_all_streets.csv) · [Methods](reference/methods_and_decisions.md) · [Assignment checklist](reference/assignment_checklist.md)

## Rebuild from committed data

From the repository root with R 4.4+ and `sf`, `dplyr`, `tidyr`, `pROC`, `spdep`, `scales`, `ggplot2`, `knitr` and `jsonlite` installed, run

```bash
Rscript scripts/run_review.R
```

This runs steps 07–12 and checks without network access. Step 10 uses the committed map geometry in `data/processed/figure_context.rds`. Run `Rscript scripts/check_review.R` separately to verify count errors, event flags, group totals, spatial folds and shortlist consistency.

To rebuild the website, run the following command from the repository root with the Quarto CLI installed. The searchable ranking uses `jsonlite` and the included `ranking-table.html` template. Open `docs/index.html` to view the result.

```bash
quarto render
```

## Repository layout

```
scripts/     the pipeline, numbered in run order (see below)
data/raw/        downloaded inputs (not in git; recreated by script 01)
data/processed/  cleaned tables the analysis reads (in git, so the report renders without re-downloading)
outputs/         the 2026 ranking and every results table as CSV
figures/         PNG figures for the write-up
docs/            rendered Quarto website for GitHub Pages
reference/       assignment brief, the city's memo, methods and decisions, checklist
```

## Full rebuild with source downloads

Requirements: R 4.4 or newer with `sf`, `dplyr`, `tidyr`, `readr`, `jsonlite`, `tidycensus`, `pROC`, `spdep`, `scales`, `ggplot2`.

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
| `07_model.R` | Fits and validates three school-hour count models | `model_results.rds`, `outputs/tables/` |
| `08_rank_2026.R` | 2026 ranking, shortlist and full-precision scenario checks | `outputs/ranking_2026_*.csv` |
| `09_models_tried.R` | Models tried and dropped | `outputs/tables/models_tried*.csv` |
| `10_figures.R` | Figures | `figures/` |
| `11_equity.R` | Who wins, who loses: allocation and errors by income and school type | `outputs/tables/equity_*.csv` |
| `12_annual_validation.R` | Annual errors with fixed coefficients and annual refitting | `outputs/tables/annual_validation.csv` |
| `_selection.R` | Shared campus and road overlap rules | - |
| `_model_spec.R` | The model formula and metrics, shared by the analysis scripts | - |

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

The analysis and rendered Quarto report include all four team contributions. GitHub Pages deployment, portfolio links and the final pitch still need team review.


## Report

The [Quarto source](index.qmd) renders to [HTML](docs/index.html). The report evaluates the three school-hour count models separately, then describes the combined 2026 priority list and its distribution across groups.
