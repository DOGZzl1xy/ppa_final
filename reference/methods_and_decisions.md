# Methods and decisions

These are working notes. The current write-up is `index.qmd` at the repository root; where the two differ, the write-up is newer. Section 13 lists what changed on the dev2 branch.

The supporting CSV files are in `outputs/tables/` unless otherwise indicated.

## 1. The decision

The proposed annual review lets OTIS and partners compare school streets across the city. [Philadelphia Code §12-3403](https://codelibrary.amlegal.com/codes/philadelphia/latest/philadelphia_pa/0-0-0-286383) lists seven specific school-zone segments and allows up to five active at once. A high citywide rank calls for review. Expanding eligibility requires separate authorization. The ordinance does not require annual turnover.

The [March 2025 methods memo, pp. 1 and 3](city_ASE_school_zones_memo_2025-03.pdf) informs the 5/3/1 weights, 800 ft reach and 50 ft crash distance. The city’s final locations play no role in model validation.

## 2. The product

The product reports three expected school-hour crash counts per street for next year. After estimation, `08_rank_2026.R` uses **5 × predicted KSI + 3 × predicted pedestrian + predicted speeding-related crashes** to order streets for field review. These policy weights never enter training, model selection or error measurement. Alternative ordering scenarios are saved separately in `forecast_scenarios.csv`.

- Output: `outputs/ranking_2026_shortlist.csv` (one street per campus, no overlapping zones on the same street) and `outputs/ranking_2026_all_streets.csv`.
- Each row: school, street, predicted score, expected pedestrian / speeding / KSI crashes, the last three years of actual crashes, and labels (city pilot zone, corridor cameras existing or approved, school type, income group, council district).
- **Annual review.** Refresh the data and flag five sites for field review. Prior sites can return. Check observed speeds, crossing demand, recent interventions and actual school hours before changing any deployment.
- Compare the [alternative rankings](../outputs/tables/forecast_scenarios.csv) with the [base shortlist](../outputs/ranking_2026_shortlist.csv). The corridor and pilot fields are context labels and never enter the fitted model.

## 3. Unit of analysis

**One school campus x one street that fronts it** (`03_build_school_zones.R`, `05_build_street_panel.R`; figure `unit_definition.png`).

| Step | Rule | Why |
|---|---|---|
| Schools | 482 of 490 kept: district, charter, archdiocesan and private. Dropped: 6 pre-K/kindergarten-only, 1 virtual school, 1 record with no name or type | The city's own list includes a parochial school; no K-12 students walk to the dropped sites |
| Campus | Schools on the same parcel are one campus (456 campuses) | Co-located schools share one frontage |
| Fronting street | A street (class 2-5: arterial to local) passing within 100 ft of the parcel | 100 ft reaches the centerline of wide arterials |
| Set-back campuses | 8 campuses with no street within 100 ft use the street in their address (within 600 ft), else the nearest street | e.g. Widener Memorial sits 365 ft back from Olney Ave |
| Reach | Each fronting street is followed to 800 ft from the parcel | The median total centerline length is 1,655 ft. The GIS screen can exceed the [1,600 ft legal zone limit](https://www.pacodeandbulletin.gov/secure/pacode/data/067/chapter212/s212.501.html) because parcel width and parallel centerlines add length. Verify actual limits separately. |
| Crash counting | Crashes within 50 ft of the street centerline | Same tolerance as the city memo |

Result: **1,826 street units**.

Differences from the city's method: the city uses PennDOT's road network and network distance, sums all of a school's segments into one score, and edits segments by hand. We use the city's centerline file, straight-line reach, and keep each street separate so the output names a street.

Consequences to state openly:
- A crash at an intersection is counted on both streets. Units from neighbouring schools on the same street can overlap. The shortlist removes same-street overlaps. Cross-street duplication can remain. Moran's I excludes overlapping neighbours (section 8).
- We tried the campus as the unit first. A campus forecast can pool several streets and cannot identify the frontage [`models_tried_campus_unit.csv`].

## 4. Outcome and coverage

We count reported crashes on weekdays **from 07:00 to 15:59, excluding July and August**. Records with unknown hour cannot enter this window. It approximates school activity and includes some holidays and closures. The data do not establish each school's bell times, enforcement hours or whether students were involved.

| Outcome | Annual mean across street units, 2023–25 | Street-years with zero |
|---|---:|---:|
| Killed or seriously injured (KSI) | 42 | 97.7% |
| Pedestrian | 179.7 | 91.2% |
| Speeding-related | 47 | 97.5% |

A single crash may enter several categories. These counts measure reported events and cannot establish individual risk or lives saved. Speeding is an officer-coded factor. Near misses, unreported crashes and people avoiding unsafe streets are missing.

`02_clean_crashes.R` uses one source per year to avoid duplicates across rolling releases. It takes 2013–17 from Vision Zero, 2018 from the 2018–22 release, 2019–20 from 2019–23 and 2021–25 from 2021–25. The 2020–24 release lacked times for most 2020 records. The cleaning step dropped eight invalid coordinates. See `outcome_sparsity.csv` and `figures/crash_trends.png`. The citywide chart includes roads beyond campus frontages.

## 5. Model

Three Poisson regressions estimate annual counts of pedestrian, speeding-related and fatal or serious-injury crashes. The target and the street's own type-specific lagged counts use the same school-hour definition. Broader context uses all hours to help with sparse outcomes. Year effects adjust for common shifts by category. For a future year we reuse the latest estimated year effect. See `scripts/_model_spec.R`.

We keep 2020 and 2021. Excluding those training targets removes 29% of training observations. Pedestrian AUC moves from 0.801 to 0.800, speeding-related AUC from 0.803 to 0.801 and KSI AUC from 0.799 to 0.791. Earlier pandemic observations can still appear in lagged features. Forecasts for 2026 use 2023–25 crash history.

## 6. Predictors

| Predictor | Measurement | Interpretation |
|---|---|---|
| Own category history | Previous year and three-year sum, in the target window | Recent and persistent local risk |
| All crashes on this street | Prior three years, all hours | Broader crash activity |
| Same category around the campus | Prior three years across campus frontage, all hours | Shared school surroundings |
| Same category in the surrounding ring | Prior three years, 800–1,600 ft from parcel, all hours | Neighbourhood context |
| Street length and class | Log feet and categorical class 2–5 | Extent and road function |
| Speed limit | At least half of length at 30 mph or above | Posted speed environment |
| Signals | Count within 50 ft | Intersection complexity |
| Bus activity | Fall 2019 weekday boardings and alightings within 100 ft | Proxy for foot traffic |
| Year | Categorical fixed effects | Common changes over time |

Crash histories and bus activity use log(1 + x). In `coefficients.csv`, OUT stands for the fitted category and sh marks school hours. Associations cannot identify the effect of changing a road feature. Income, school type, pilot and corridor status are used for description only.

## 7. Time alignment

We fit 2016–22 outcomes, then predict 2023, 2024 and 2025 using the same coefficients. Each year uses only previous years' crashes as predictors. For example, 2024 can use observed 2023 history. A separate expanding-window replay refits through the previous year. The 2026 ranking refits through 2025.

Static street features, school locations and 2019 ridership cannot reconstruct historical conditions for every year. We omit the 2025 High Injury Network because it incorporates test-period crashes. The comparisons informed model choice, so the three test years provide exploratory evidence. Future years are needed for independent confirmation.

## 8. Evaluation

Each model has 5,478 held-out street-years. **MAE** gives the average absolute difference between the expected and observed count. **RMSE** puts more weight on large errors. Both are in crashes per street-year. MAPE would divide by zero in 91–98% of observations, so we omit it. Small errors are common for rare outcomes and should be interpreted with their observed frequencies.

| Crash type | Mean observed | Mean predicted | MAE | RMSE | ROC AUC |
|---|---:|---:|---:|---:|---:|
| Pedestrian | 0.0984 | 0.0984 | 0.1538 | 0.3083 | 0.8005 |
| Speeding-related | 0.0257 | 0.0251 | 0.0470 | 0.1569 | 0.8027 |
| KSI | 0.0230 | 0.0221 | 0.0423 | 0.1496 | 0.7986 |

**Event discrimination.** For each type, an event means one or more reported crashes that year. ROC AUC measures the ability to rank an event above a non-event. An AUC of 0.80 does not imply 80% of street-years were classified correctly. See `accuracy_by_outcome.csv` and `figures/roc_by_outcome.png`.

**Thresholds.** To illustrate the trade-off between missed events and false alarms, we flag the highest 5% of expected counts for each year and type separately. We also report a narrower 1% screen. These use the same two cutoffs across districts and groups, with 91 or 18 units per year after rounding and unit ID to break ties. No threshold was optimised on the test outcomes. A street may be flagged for several types. These screens are independent of the five-site policy decision.

| At 5% | True positives | False positives | False negatives | True negatives | Sensitivity | Specificity |
|---|---:|---:|---:|---:|---:|---:|
| Pedestrian | 110 | 163 | 371 | 4,834 | 22.9% | 96.7% |
| Speeding-related | 43 | 230 | 95 | 5,110 | 31.2% | 95.7% |
| KSI | 34 | 239 | 90 | 5,115 | 27.4% | 95.5% |

Only about 6% of positive street-years are flagged at the 1% cutoff. Even at 5%, most positive street-years fall outside the screen. A low rank alone cannot establish that a street is safe. See `confusion_by_outcome.csv`.

**Year-to-year variation.** Fixed-model speeding-related AUC fell from 0.854 in 2023 to 0.741 in 2025. The pooled result masks this variation. `annual_validation.csv` also reports expanding-window fits using only preceding years.

**Spatial validation.** During 2016–22, we held each of ten council districts out in turn and pooled the held-out predictions. Separately, we averaged observed minus predicted counts for 2023–25 within each street. Moran's I uses the five nearest neighbours with non-overlapping counting zones and a one-sided test for positive clustering.

| Crash type | In-sample MAE | Held-out district MAE | Held-out district AUC | Residual Moran's I | p-value |
|---|---:|---:|---:|---:|---:|
| Pedestrian | 0.1929 | 0.1943 | 0.800 | 0.010 | 0.214 |
| Speeding-related | 0.0542 | 0.0546 | 0.793 | 0.016 | 0.109 |
| KSI | 0.0312 | 0.0315 | 0.804 | −0.026 | 0.972 |

Spatial MAEs were close to the training errors. None of the three residual tests detected significant positive clustering at 5%. See `cv_summary.csv`, `spatial_cv_by_council_district.csv` and `morans_i.csv`.

## 9. Models tried and dropped

`models_tried.csv` records the modelling process by outcome. We tested removing year effects, pandemic training targets, broader road context or bus activity, adding neighbourhood effects and fitting a two-part logistic and Poisson model. The two-part fit changed each AUC by less than 0.003 and required twice as many fits. We kept the simpler Poisson models with year effects and street context.

The all-hours experiment predicts a different quantity. We record only its discrimination for each school-hour event in the model development table. The campus experiment in `models_tried_campus_unit.csv` uses a different unit and cannot identify a street.

## 10. Limitations and safeguards

Check actual school schedules, recent interventions, crossing demand and legal boundaries before taking action. Corridor labels reflect an October 2025 snapshot and cannot establish activation dates. Record start and end dates because interventions can change observed crashes and therefore future predictors. A falling score alone cannot establish whether removal is safe. No part of the analysis estimates the causal effect of enforcement.

## 11. Who wins, who loses

The 5% diagnostic screen uses one citywide cutoff per year and outcome. Group-specific errors in `equity_errors_by_group.csv` show how that rule performs across neighbourhoods and schools. A false negative can leave a street out of review. A false positive can divert attention from other sites. Neither outcome establishes that a camera would prevent a crash.

- **Pedestrian crashes.** The screen identified 18 of 172 positive street-years at district K–8 schools (10.5%) and 24 of 86 at district high schools (27.9%). A narrow screen could overlook many K–8 locations.
- **KSI crashes.** The screen flagged 151 of 2,266 zero-event street-years in low-income tracts (6.7%) and 30 of 1,491 in high-income tracts (2.0%). Observed KSI counts also differed, averaging 0.028 and 0.017 respectively. Small event counts make comparisons uncertain.
- **Speeding-related crashes.** Sensitivity was 42.6% in low-income tracts and 18.8% in high-income tracts. The direction of differences depends on the outcome and metric.

Tract income terciles use cut points of $47,819 and $72,821. ACS uncertainty crosses a cutoff at 279 of 456 campuses. We also report results excluding these cases and omit the single special-education campus from school-type comparisons. Reporting differences and crash severity are hard to separate. Neighbourhood data cannot establish who would pay fines. See `equity_reporting_check.csv` and `equity_who_pays_context.csv`.

The 2026 shortlist is described separately in `equity_shortlist_2026_composition.csv`. Its first five locations span two council districts. Actual school schedules and crossing conditions still need field checks.

## 12. Decision log

Use three school-hour Poisson forecasts. Evaluate their count errors, event discrimination, spatial performance and group differences separately. Apply prioritisation weights only to future forecasts. Refit annually and monitor changes in reporting and interventions.

## 13. Changes on dev2

- **Decision replay.** `13_site_replay.R` picks 5, 18 and 91 sites a year with the shortlist rules and counts the school-hour points that followed, for the forecast, the five-year count, the all-hours model and a combined rule. It covers 2020-2022 (refit each year on earlier years, never used to compare variants) and the 2023-2025 hold-out. Over six years: five sites, history 143, combined 130, forecast 128; 18 sites, combined 377, forecast 358, history 325; 91 sites, forecast 1,122, combined 1,084, history 937. The earlier five-site table covered 2023-2025 only and overstated the five-year count's lead.
- **Camera candidates.** `08_rank_2026.R` adds `outputs/camera_candidates_2026.csv`: streets ordered by the lower of their forecast and five-year-history percentiles, with and without corridors that already have cameras. The review list stays on the forecast.
- **One list for equity.** `11_equity.R` also judges the top 5% of the combined forecast, the five-year count and the combined rule, and recomputes who enters and leaves the list and who pays on school hours. The per-type tables are unchanged.
- **Models tried.** Added school type (same AUC; K-8 detection from 11.1% to 13.7%) and five-year history (no gain).
- **Calibration.** `10_figures.R` restores the decile calibration figure for the combined score.
- **Layout.** Reference documents moved from `docs/` to `reference/`; `docs/` now holds the rendered report.

