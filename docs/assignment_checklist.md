# Assignment checklist

What the brief ([assignment_brief.pdf](assignment_brief.pdf)) asks for, and where it is in this repository.
Due: repository and write-up Thursday December 10, 8:00 PM. Pitch Friday December 11, 2:00 PM.

## Rules of the challenge

| Requirement | Status | Where |
|---|---|---|
| One primary dataset from the menu | Done | Traffic crashes |
| At least one other source (ACS, OpenDataPhilly, or used this semester) | Done | School parcels, street centerlines, signals, speed limits, SEPTA, ACS |
| Only methods covered this semester | Done | Poisson regression, logs, categorical variables, temporal lags, year fixed effects, counts within buffers |
| Unit of analysis fits the decision | Done | Campus × street with an 800 ft parcel buffer. Field checks establish legal boundaries. Methods section 3 |
| Say what the outcome measures and misses | Material ready | Methods section 4 |
| Model type follows from outcome type | Done | Counts -> Poisson. Methods section 5 |
| Each predictor: what it captures, how measured | Done | Methods section 6 |
| Time alignment | Checked with caveats | Crash lags precede the target. Static street snapshots and 2019 ridership limit historical comparability. See section 7. |
| Out-of-time testing | Done | `07_model.R`, `outputs/tables/accuracy_by_outcome.csv` |
| Spatial (leave-one-group-out) cross-validation | Done | `07_model.R`, `spatial_cv_by_council_district.csv` |
| Evaluation with course metrics | Done | MAE, RMSE, AUC, confusion matrix, sensitivity, specificity. MAPE is undefined (most actual values are 0) |
| Moran's I on errors | Done | `morans_i.csv`, `figures/moran_scatter.png` |
| Errors broken out by neighbourhood or group | Done | `11_equity.R`, `equity_errors_by_group.csv`; by council district in `spatial_cv_by_council_district.csv` |

## Supporting evidence

- Compare five selections per year in `outputs/tables/top5_summary.csv` and `top5_selected.csv`. Results use the same campus and same-street rules as the 2026 list.
- Compare school-hour and all-hours rankings on the same observed school-hour events in `models_tried_school_hours.csv` and `replay_by_capacity.csv`. See `figures/selection_comparison.png`.
- For weights and road length, use `forecast_overlap.csv` and `forecast_scenarios.csv`. See methods section 8.
- The team still needs to publish the Quarto report and link it from every member’s portfolio.

## Write-up (Quarto, GitHub Pages)

| Section the brief requires | Status | Material |
|---|---|---|
| Executive summary a city official can read in two minutes, starting with what changes | **To write** | README top section; Methods sections 1-2 and 8 |
| Exploratory analysis and data cleaning decisions | **To write** | Methods sections 3-4; `figures/crash_trends.png`, `unit_definition.png`; `outcome_sparsity.csv` |
| Full reproducible model-building process, including models tried and dropped | Code done, **to write** | `07_model.R`, `09_models_tried.R`; Methods sections 5-9 |
| Who wins and who loses, backed by error analysis | Analysis done, **to write** | Methods section 11; `equity_*.csv`; `figures/equity_allocation.png`, `equity_errors.png` |
| Limitations and safeguards | Material ready, **to write** | Methods section 10 |
| Statement of each member's contribution | **To write** | Team |

## Repository

| Requirement | Status |
|---|---|
| README | Done |
| Data sources or download scripts | Done (`01_download_data.R`) |
| Code that renders without errors | Verified steps 07–12 and checks from committed inputs with `run_review.R`. Quarto document pending |

## Pitch (5 minutes)

| Part | Material |
|---|---|
| Decision makers, today’s process and where a forecast helps | Methods section 1 |
| The product: what, at what unit, when | Methods section 2; `outputs/ranking_2026_shortlist.csv` |
| What changes next month | Methods section 2 |
| The evidence | `outputs/tables/top5_summary.csv` and Methods section 8, including the stronger five-year school-hour history at five picks |
| Who wins, who loses | Methods section 11; `figures/equity_allocation.png`, `equity_errors.png` |
