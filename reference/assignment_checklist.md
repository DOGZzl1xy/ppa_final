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

- Evaluate all three counts separately using `accuracy_by_outcome.csv`, `annual_validation.csv` and `cv_summary.csv`.
- Show ROC curves and explain the 1% and 5% diagnostic cutoffs using `figures/roc_by_outcome.png` and `confusion_by_outcome.csv`.
- Keep the 2026 priority list separate from model validation. See methods sections 2 and 8.
- The Quarto source and rendered HTML are included. Verify Pages deployment and add each portfolio link.

## Write-up (Quarto, GitHub Pages)

| Section the brief requires | Status | Material |
|---|---|---|
| Executive summary a city official can read in two minutes, starting with what changes | Done in `index.qmd` | README top section; Methods sections 1-2 and 8 |
| Exploratory analysis and data cleaning decisions | Done in `index.qmd` | Methods sections 3-4; `figures/crash_trends.png`, `unit_definition.png`; `outcome_sparsity.csv` |
| Full reproducible model-building process, including models tried and dropped | Done in `index.qmd` | `07_model.R`, `09_models_tried.R`; report section 2 |
| Who wins and who loses, backed by error analysis | Done in `index.qmd` | Report section 5; `equity_*.csv` and figures |
| Limitations and safeguards | Done in `index.qmd` | Report section 6 |
| Statement of each member's contribution | Xuanyu's entry remains to complete | Report section 7 |

## Repository

| Requirement | Status |
|---|---|
| README | Done |
| Data sources or download scripts | Done (`01_download_data.R`) |
| Code that renders without errors | Verified steps 07–12 and checks from committed inputs with `run_review.R`; `quarto render` builds the HTML report |

## Pitch (5 minutes)

| Part | Material |
|---|---|
| Decision makers, today’s process and where a forecast helps | Methods section 1 |
| The product: what, at what unit, when | Methods section 2; `outputs/ranking_2026_shortlist.csv` |
| What changes next month | Methods section 2 |
| The evidence | Methods section 8, `outputs/tables/accuracy_by_outcome.csv` and `figures/roc_by_outcome.png` |
| Who wins, who loses | Methods section 11; `figures/equity_allocation.png`, `equity_errors.png` |
