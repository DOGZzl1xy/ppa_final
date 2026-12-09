# Which five Philadelphia school streets deserve a closer look in 2026?

**MUSA 5080 Final Challenge · Fall 2026**

**Keep the school-hour forecast as the primary model and the all-hours forecast as a comparator.** We rank 1,826 campus–street pairs by next year's expected score during weekdays from 7 am to before 4 pm, excluding July and August. This approximates school activity. We do not observe individual bell schedules, holidays or whether a child was involved.

Three Poisson regressions estimate counts of crashes involving death or serious injury (KSI), pedestrians and speeding. We weight them 5, 3 and 1 respectively. The annual shortlist keeps one street per campus and skips overlapping segments on the same street. Sites may return in later years.

## How the methods compare

Each method picked five sites per year for 2023–25. We evaluated all four rankings against the same **observed school-hour outcomes**. A hit means at least one crash in a scored category that year. AUC measures discrimination across all 5,478 street-years.

| Ranking | Hits in 15 selections | Observed points | Citywide AUC |
|---|---:|---:|---:|
| School-hour model | 10 | 61 | 0.8045 |
| All-hours model | 9 | 45 | 0.8053 |
| Previous five years, school hours | 12 | 78 | 0.7177 |
| Previous five years, all hours | 8 | 43 | 0.7718 |

The school-hour model forecasts the quantity we care about and its five picks captured more points than the all-hours model. Their citywide AUCs were nearly identical. **Five-year school-hour history performed best at five picks.** Keep it alongside the forecast in the decision brief. With only three test years, the evidence for choosing among rankings at five sites is limited. At 18 and 91 sites per year the school-hour forecast captured more points per selection than either history.

![Observed school-hour points by annual review capacity](figures/selection_comparison.png)

The two models share four of five [2026 picks](outputs/tables/forecast_windows.csv). The school-hour model includes Roman Catholic High School on Vine St in place of High School of the Future on W Girard Ave. See the [capacity and annual refit tests](outputs/tables/replay_by_capacity.csv), [weight and length checks](outputs/tables/forecast_overlap.csv) and [group errors](outputs/tables/equity_errors_by_group.csv).

The five places are candidates for review. The current [city ordinance](https://codelibrary.amlegal.com/codes/philadelphia/latest/philadelphia_pa/0-0-0-286383) names seven specific school-zone segments and permits up to five active at once. The citywide screen does not confer eligibility or estimate the effect of installing or removing a camera. Verify school travel times, road limits and recent interventions separately.

[2026 shortlist](outputs/ranking_2026_shortlist.csv) · [Annual selections](outputs/tables/top5_selected.csv) · [Backtest results](outputs/tables/top5_summary.csv) · [Methods](docs/methods_and_decisions.md) · [Assignment checklist](docs/assignment_checklist.md)

## Rebuild from committed data

From the repository root with R 4.4+ and `sf`, `dplyr`, `tidyr`, `pROC`, `spdep` and `ggplot2` installed, run

```bash
Rscript scripts/run_review.R
```

This runs steps 07–12 and checks without network access. Step 10 uses the committed map geometry in `data/processed/figure_context.rds`. Run `Rscript scripts/check_review.R` separately to verify the annual selections, scenario overlap and aggregate scores. The Quarto write-up can read the CSVs in `outputs/tables/` directly.

## Repository layout

```
scripts/     the pipeline, numbered in run order (see below)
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
| `07_model.R` | Fits both models and validates the school-hour forecast | `model_results.rds`, `outputs/tables/` |
| `08_rank_2026.R` | 2026 ranking, shortlist and full-precision scenario checks | `outputs/ranking_2026_*.csv` |
| `09_models_tried.R` | Models tried and dropped | `outputs/tables/models_tried*.csv` |
| `10_figures.R` | Figures | `figures/` |
| `11_equity.R` | Who wins, who loses: allocation and errors by income and school type | `outputs/tables/equity_*.csv` |
| `12_top5.R` | Replays 5, 18 and 91 annual selections, with refit, tie and threshold checks | `outputs/tables/top5_*.csv` |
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

The analysis is ready for team review. The Quarto report, GitHub Pages publication, portfolio links, contributor statement and final pitch remain with the team.
