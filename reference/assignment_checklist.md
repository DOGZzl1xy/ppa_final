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
- Test the decision itself with `13_site_replay.R`: 5, 18 and 91 picks a year in 2020-2022 (refit each year) and 2023-2025 (hold-out).
- Keep the 2026 lists separate from model validation. The 5/3/1 weights apply only to ordering.

## Write-up (Quarto, GitHub Pages)

| Section the brief requires | Status | Where in `index.qmd` |
|---|---|---|
| Executive summary a city official can read in two minutes, starting with what changes | Done | Executive summary |
| Exploratory analysis and data cleaning decisions | Done | Section 2 |
| Full reproducible model-building process, including models tried and dropped | Done | Section 3; code in `scripts/` |
| Who wins and who loses, backed by error analysis | Done | Section 6 |
| Limitations and safeguards | Done | Section 7 |
| Statement of each member's contribution | **Three rows to complete** | Section 8 |

## Repository

| Requirement | Status |
|---|---|
| README | Done |
| Data sources or download scripts | Done (`01_download_data.R`) |
| Code that renders without errors | `run_review.R` rebuilds steps 07-13 and passes `check_review.R`; `quarto render` builds `docs/` |
| GitHub Pages | **To do**: Settings > Pages > deploy from `/docs` on the submitted branch, then link from each portfolio |

## Pitch (5 minutes)

| Part | Material |
|---|---|
| Decision makers, today’s process and where a forecast helps | Methods section 1 |
| The product: what, at what unit, when | Methods section 2; `outputs/ranking_2026_shortlist.csv` |
| What changes next month | Methods section 2 |
| The evidence | `index.qmd` section 4; `figures/site_replay.png`, `figures/roc_by_outcome.png` |
| Who wins, who loses | `index.qmd` section 6; `figures/equity_screen.png` |
