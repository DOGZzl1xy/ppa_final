# Which five Philadelphia school streets deserve a closer look in 2026?

**MUSA 5080 Final Challenge · Fall 2026** · Oscar Luo, Chenyan Zhao, Xuanyu Zhou, Terry Xu

**[Read the report](https://dogzzl1xy.github.io/ppa_final/)** · **[Pitch slides](https://oscarcarrotluo.github.io/school-streets-pitch/)**

Philadelphia chose its first school zones for speed cameras by adding up past crashes. We give the city a yearly forecast instead: expected pedestrian, speeding-related and fatal or serious-injury (KSI) crashes during school hours for each of the 1,826 streets that front a school. Every spring, OTIS gets a ranked list of the streets to review next. Using the city's own 5/3/1 crash weights, the top 5% of streets by our forecast found 37% more street-years with a pedestrian or KSI crash than a ranking built from the previous five years of crashes.

School hours are weekdays from 7 am to before 4 pm, excluding July and August.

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

After validation, we refit through 2025 and turn the three predicted counts into a [2026 priority list](outputs/ranking_2026_shortlist.csv). The 5/3/1 weights enter only at this step. The shortlist keeps one street per campus and skips overlapping segments on the same street. Sites can return in later years.

The five streets are where field review should start in 2026. None of them is one of the seven current pilot zones. A field visit then checks observed speeds, crossing demand and recent changes before the city decides on cameras, crossing guards or traffic calming.

[2026 shortlist](outputs/ranking_2026_shortlist.csv) · [All street forecasts](outputs/ranking_2026_all_streets.csv) · [Methods](reference/methods_and_decisions.md) · [Assignment checklist](reference/assignment_checklist.md)

## Rebuild from committed data

From the repository root with R 4.3+ and `sf`, `dplyr`, `tidyr`, `knitr`, `pROC`, `spdep`, `scales` and `ggplot2` installed, plus [Quarto](https://quarto.org), run

```bash
Rscript scripts/run_review.R
```

This runs steps 07–12 and checks without network access. Step 10 uses the committed map geometry in `data/processed/figure_context.rds`. Run `Rscript scripts/check_review.R` separately to verify count errors, event flags, group totals, spatial folds and shortlist consistency. Run `quarto render` to regenerate the report in `docs/`.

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

## Report

The [Quarto source](index.qmd) renders to the [project website](https://dogzzl1xy.github.io/ppa_final/). It covers the decision, data cleaning and exploration, the models we tried, validation against simple baselines and the city's current scoring, the 2026 review list, and who gains and who loses.
