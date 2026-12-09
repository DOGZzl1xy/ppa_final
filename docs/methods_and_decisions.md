# Methods and decisions

Source material for the write-up and the pitch. Every number here comes from the scripts in this repository; the table that holds it is named in brackets (all under `outputs/tables/`).

## 1. The decision

The proposed annual review lets OTIS and partners compare school streets across the city. [Philadelphia Code §12-3403](https://codelibrary.amlegal.com/codes/philadelphia/latest/philadelphia_pa/0-0-0-286383) lists seven specific school-zone segments and allows up to five active at once. A high citywide rank calls for review. Expanding eligibility requires separate authorization. The ordinance does not require annual turnover.

The [March 2025 methods memo, pp. 1 and 3](city_ASE_school_zones_memo_2025-03.pdf) informs the 5/3/1 weights, 800 ft reach and 50 ft crash distance. Our five-year school-window benchmark approximates one scoring step on our own geometry. It excludes July and August and omits manual edits and the other considerations behind the final selections. The authorized list is not a ground-truth outcome.

## 2. The product

A ranking of school-zone streets by **expected crash score next year**.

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
- A crash at an intersection is counted on both streets. Units from neighbouring schools on the same street can overlap. This is handled in the shortlist (de-duplication) and in Moran's I (section 8).
- We tried the campus as the unit first. It ranks campuses equally well but cannot say which street [`models_tried_campus_unit.csv`].

## 4. Outcome

Three counts per street unit per year, **all hours, all days**:

| Outcome | Field in the crash data | Per year across all units (2023-2025) | Street-years with zero |
|---|---|---|---|
| Pedestrian crashes | `pedestrian` | 486 | 82% |
| Speeding-related crashes | `speeding_related` | 227 | 90% |
| KSI crashes | `fatal_or_susp_serious_inj` | 200 | 91% |

Combined score = 5 x KSI + 3 x pedestrian + 1 x speeding-related. These policy weights emphasize severe injury and pedestrians. A crash can contribute to multiple categories. Scores measure weighted reported events, not unique crashes or expected lives saved.

**What the outcome measures and misses** (the brief asks for this):
- It records crashes **reported to police**, not danger. Near-misses and unreported crashes are absent. Total reported crashes fell from 9,129 (2019) to 5,617 (2025) (`crash_trends.png`); we cannot tell how much is fewer crashes and how much is less reporting.
- "Speeding-related" is the reporting officer's judgement. It is **not** a measure of how many drivers speed; we have no speed data.
- KSI counts jump 47% in 2019 with no rise in total crashes, which points to a change in how injuries were classified.
- Pedestrian crashes fell 35% in 2020 and have not returned.
- A street where few children walk because it feels dangerous will show few pedestrian crashes.

**Time window.** Use all hours to screen for persistent street risk. Across 1,826 units, only about 42 school-window KSI events occur per year. The all-hours and school-window forecasts have similar AUC for a positive school-window score (0.805 and 0.804). At five picks the results differ, so we also show a direct school-window comparison below. Neither window isolates crashes involving children.

"School hours" follows the city memo (weekdays 7:00-15:59) and additionally excludes July and August. The law ties enforcement to each school's own flasher times, which are not published; this is a limitation.

Crash data handling (`02_clean_crashes.R`): the city publishes rolling five-year files with different column names. Each year is taken from one file so no crash is counted twice: 2013-2017 from the Vision Zero file, 2018 from 2018-2022, 2019-2020 from 2019-2023 (the 2020-2024 file has blank time of day for 95% of 2020 crashes), 2021-2025 from 2021-2025. 106,698 crashes; 8 dropped for bad coordinates.

## 5. Model

Three **Poisson regressions**, one per outcome, because the outcomes are counts. Specification in `scripts/_model_spec.R`.

- Zeros are common but **not in excess**: the share of zeros Poisson expects matches the data, and a two-part model (logistic then Poisson) did no better [`models_tried.csv`]. Dispersion is close to 1.
- **Year fixed effects** absorb the citywide level shifts in section 4. Estimated multipliers relative to 2016: pedestrian 0.60 in 2020 and 0.80 in 2022; KSI 1.33 in 2019 and 1.97 in 2022. When forecasting a year with no estimated effect, the latest one is reused; each outcome has its own multiplier, so combined rankings can change.
- **Keep 2020–21.** Removing those training targets reduces the sample by 29%. High-risk AUC moves from 0.8616 to 0.8612 and the same five sites are selected in each replay year. Previous-year and three-year histories still contain pandemic observations where relevant. The 2026 forecast uses 2023–25 lags. Year effects capture common shifts, but individual schools may have changed differently.
- Prediction window: **the next calendar year**.

## 6. Predictors

| Predictor | What it captures | How measured |
|---|---|---|
| Own history: previous year and previous three years of the same crash type | Persistent risk on this street | Counts within the unit, logged |
| All crashes on the street, previous three years | General crash exposure; the strongest predictor, especially for KSI | Count, logged |
| Same crash type across the campus frontage, including this street | Risk around the school as a whole | Count, logged |
| Same crash type in the ring 800-1,600 ft from the parcel | Neighbourhood-level risk (a spatial lag) | Count, logged |
| Street length | Longer unit, more room for crashes | Feet, logged |
| Street class | Arterial vs collector vs local | City centerline `class` 2-5, categorical |
| Speed limit 30 mph or more | Faster design speed | City speed-limit ranges, majority of unit length |
| Signalized intersections | Intersection complexity | Count within the 50 ft zone |
| Bus activity | People on foot | SEPTA Fall 2019 weekday boardings + alightings within 100 ft, logged |
| Year | Citywide level shifts | Fixed effect |

Findings worth a sentence in the pitch [`coefficients.csv`]:
- In this fit, the street's KSI history has little independent signal after controlling for all crashes and other features. This does not imply severe crashes are unimportant.
- Compared with major arterials, local streets have about half the pedestrian and KSI crash rate and less than half the speeding-related rate, other things equal.
- Coefficients describe association. Safety features are placed where risk is high, so they must not be read as effects.

Not used, and why: PennDOT traffic volumes (not an allowed source, and no gain); traffic-calming devices (almost none before 2022); crossing guards (no dates, and placed where risk is high); enrolment (missing for all private schools); the 2025 High Injury Network (built from the test-period crashes: leakage).

## 7. Leakage

- Every predictor for year *t* uses crash years before *t*.
- Train on target years 2016-2022, test on 2023-2025. The fitted models exclude test outcomes. Predictions refresh the lags each year, so 2024 can use observed 2023 crashes. Model comparisons share the same test years and are exploratory.
- Remaining caveat: street class, speed limits, signals (current snapshot) and bus ridership (2019) are applied to all years.

## 8. Validation

All on the out-of-time test, 2023-2025 (`07_model.R`).

**Accuracy per street-year** [`accuracy_by_outcome.csv`]

| Outcome | MAE: 3-yr average | MAE: model | RMSE: 3-yr average | RMSE: model | AUC: 3-yr average | AUC: model |
|---|---|---|---|---|---|---|
| Pedestrian | 0.312 | 0.313 | 0.602 | 0.538 | 0.743 | 0.827 |
| Speeding-related | 0.193 | 0.189 | 0.413 | 0.356 | 0.667 | 0.803 |
| KSI | 0.166 | 0.163 | 0.396 | 0.342 | 0.678 | 0.826 |
| Combined score | 1.623 | 1.540 | 3.119 | 2.757 | 0.759 | 0.832 |

AUC here asks whether the prediction separates streets with at least one such crash from streets with none. The model matches the simple average on MAE and beats it on RMSE and AUC.

**Calibration.** Predicted and actual mean scores agree across deciles; top decile 7.10 predicted, 7.08 actual [`calibration_score.csv`, `calibration.png`].

**Does the top of the ranking hold next year's high-risk streets?** High-risk = actual score of 8 or more (6.7% of street-years) [`ranking_test_top_1pct.csv`, `ranking_test_top_5pct.csv`, `ranking_test.png`]

| Ranking | AUC | High-risk in top 1% (54 street-years) | High-risk in top 5% (273) |
|---|---|---|---|
| City formula: 5 years back, school hours | 0.771 | 35 | 98 |
| 5 years back, all hours | 0.841 | 42 | 132 |
| Forecast (this model) | 0.862 | 46 | 137 |

**Annual five-site replay.** [Selected sites](../outputs/tables/top5_selected.csv) · [Results and tie checks](../outputs/tables/top5_summary.csv). Each method starts with every street each year, orders its scores at full precision, keeps one street per campus and skips overlapping 50 ft buffers on the same street. Previous picks may return. The wider percentage tests above operate on the raw street list.

| Ranking | All-day score ≥ 8 | Mean all-day score | School-window score > 0 | Mean school score |
|---|---:|---:|---:|---:|
| All-hours forecast | 14/15 | 25.07 | 9/15 | 3.00 |
| Five-year all-hours history | 14/15 | 25.47 | 8/15 | 2.87 |
| Five-year school-window history | 13/15 | 19.27 | 12/15 | 5.20 |
| School-window model | 15/15 | 25.67 | 10/15 | 4.07 |
| Excluding 2020–21 training outcomes | 14/15 | 25.07 | 9/15 | 3.00 |

The all-hours forecast finds four additional high-risk street-years in the top 1% versus all-hours history. At five picks the two methods tie. School-window history selects more streets with school-window crashes. Only 15 selections span three years and some sites recur. This evidence cannot establish a winner or quantify camera effects.

Eight points is an evaluation convention. A single pedestrian KSI crash can reach it. Thresholds of 5 and 11 give the main model the same 14 hits. Break ties by lower unit ID. Reversing precedence changes school-window history from 13 to 12 high-risk picks and from 12 to 11 positive school-window picks. Rankings use predicted points independently of these outcome thresholds.

**2026 sensitivity.** [Alternative lists](../outputs/tables/forecast_scenarios.csv) · [Overlap](../outputs/tables/forecast_overlap.csv). Re-score all 1,826 units before de-duplication. Equal weights (1/1/1), severity emphasis (10/3/1) and increased speeding weight (5/3/3) retain all five main street units. Points per 1,000 ft retain four, with DeBurgos replacing High School of the Future. This diagnostic changes the question to risk density. It cannot correct exposure, parallel centerlines or enforcement boundaries.

**Spatial cross-validation**, leave one council district out [`spatial_cv_by_council_district.csv`, `cv_summary.csv`]: MAE of the score 1.647, against 1.630 in-sample. By district it ranges from 1.12 (District 10) to 2.04 (District 7); errors are larger where crashes are more frequent. KSI AUC ranges from 0.74 (District 3) to 0.86.

**Moran's I on test errors** [`morans_i.csv`, `error_map.png`, `moran_scatter.png`]: score error -0.008 (p = 0.71); pedestrian error 0.023 (p = 0.04); speeding and KSI not significant. The small pedestrian residual signal warrants a spatial check of crossing exposure and missing predictors. The p-values are unadjusted across outcomes. Neighbours are the five nearest streets with non-overlapping buffers. With plain nearest neighbours I is about 0.12, but that is produced by overlapping units counting the same crashes, so it is not reported.

## 9. Models tried and dropped

`09_models_tried.R` -> [`models_tried.csv`]

| Variant | Result | Decision |
|---|---|---|
| No year fixed effects | Similar AUC | Keep fixed effects for the level shifts |
| Drop 2020-2021 | Same accuracy, 29% fewer rows | Keep the years |
| Own history only | AUC 0.812 vs 0.862 | Context and road type matter |
| Without bus activity | Slightly worse | Keep |
| Neighbourhood fixed effects | No gain | Drop |
| Two-part (logistic x Poisson) | No gain | Drop; zeros are not in excess |
| School-hours outcome | Similar AUC and different top-five picks | Keep as a comparison |
| Campus as the unit | Equal at ranking campuses | Drop; cannot name the street |

## 10. Limitations and safeguards

Limitations
- Reported crashes only; reporting changed over the period (section 4).
- Single-year counts are noisy. Even a perfect ranking would be wrong often; the model's advantage is in expectation.
- Enforcement hours differ by school and are not in the data.
- Overlapping units share crashes.
- Road features and bus ridership are snapshots.
- Camera-corridor labels come from a city map layer dated October 2025. "Existing" appears to mean in place by then (most corridors changed from "Approved" to "Existing" between March and October 2025); we could not verify enforcement dates.
- ACS tract income has wide margins of error: for 279 of 456 campuses the 90% interval crosses a tercile cut point. Equity results compare the low and high groups only.
- Widener Memorial is the only school identified as special education; the source file has no such flag.

Safeguards to recommend (policy, not model results)
- Refit every year and publish the ranking and the code.
- Record activation dates and removals. Lower counts after enforcement can feed into later lagged predictors. Investigate before withdrawing a camera solely because its predicted risk has fallen.
- Review the legal limits and current operation of each site. Consider permanent crossing improvements alongside enforcement.
- Report who is in the top of the ranking by neighbourhood income each year.

## 11. Who wins, who loses

`11_equity.R`, all on the 2023-2025 test. "Ranked" means in the citywide top 5% of a ranking that year (91 streets). Income groups are terciles of tract median household income; only **low vs high** is compared because ACS margins of error are wide. Widener Memorial is left out of school-type comparisons (one campus is not a group).

**A. Who gains: where the top of the ranking lands** [`equity_allocation.csv`, `equity_who_moves.csv`, `equity_shortlist_2026_composition.csv`, `equity_allocation.png`]

| | Low income | High income |
|---|---|---|
| All school-zone streets | 43% | 28% |
| Top 5%, city formula | 48% | 27% |
| Top 5%, forecast | 54% | 17% |

- The forecast moves camera priority **toward low-income neighbourhoods and away from high-income ones**, because that is where next year's crashes are: low-income streets average an actual score of 1.74, high-income streets 1.08.
- Streets that **enter** the top 5% when the forecast replaces the city formula (143 street-years): 41% turned out high-risk, mean actual score 7.6, 58% low income, 95% arterials. Streets that **leave** (143): 14% high-risk, mean score 2.9, 31% high income. The swap trades low-risk streets for high-risk ones.
- By school type, district high schools and charters are over-represented at the top (25% and 29% of the top 5% against 16% and 22% of streets); **district K-8 schools are under-represented** (23% against 40%).
- 2026 shortlist: of the top 20, 11 are in low-income tracts and 5 in high-income; 9 of 10 council districts appear; 8 already have corridor cameras; 4 are city pilot zones.

**B. Who is hurt when the model is wrong** [`equity_errors_by_group.csv`, `equity_miss_rate_by_method.csv`, `equity_errors.png`]

A miss may leave a high-risk street out of the review. A false alarm may direct limited resources to a street below the threshold. Neither result establishes harm, fines or the safety effect of enforcement.

| Group | Miss rate | False-alarm rate | Bias (predicted - actual) | MAE |
|---|---|---|---|---|
| Low income | 61% | 3.3% | +0.12 | 1.79 |
| High income | 70% | 1.7% | +0.05 | 1.22 |
| District K-8 | 78% | 1.7% | +0.07 | 1.37 |
| District high | 56% | 4.1% | +0.10 | 1.78 |
| Charter | 55% | 3.8% | +0.08 | 1.69 |
| Private / parochial | 56% | 2.2% | +0.09 | 1.52 |

- **Misses fall hardest on high-income neighbourhoods and district K-8 schools.** Their dangerous streets are fewer and less predictable, so more of them are missed.
- **False alarms fall hardest on low-income neighbourhoods**: a low-income street that is not high-risk is about twice as likely to be ranked as a high-income one (3.3% vs 1.7%). The model also over-predicts slightly more there (+0.12 vs +0.05 points a year). A higher false alarm rate does not identify who pays fines.
- Against the city formula, the forecast misses fewer high-risk streets in low-income tracts (61% vs 74%) and about the same in high-income tracts (70% vs 68%).
- Miss rates are high everywhere because only 5% of streets can be ranked and single-year crashes are noisy. With five cameras, most dangerous streets go without one under any ranking.
- Restricting to campuses whose income group is certain gives the same direction (low 51% missed, high 68%).

**C. Is the data itself even-handed?** [`equity_reporting_check.csv`]

The model only sees crashes reported to police. If minor crashes go unreported more often in some neighbourhoods, serious crashes make up a larger share of what is reported there. In 2021-2025 KSI crashes were 8.2% of reported crashes on low-income streets and 6.7% on high-income streets (3.3% and 2.8% in 2016-2019). This is consistent with more under-reporting of minor crashes in low-income areas, or with crashes simply being more severe there; the data cannot separate the two. If it is under-reporting, the model **understates** risk in low-income neighbourhoods, because total reported crashes are its strongest predictor.

**D. Who pays** [`equity_who_pays_context.csv`]

We have no citation data, so this part is descriptive.
- Fines fall on drivers who pass the camera, not necessarily on residents. 96% of the top 5% are arterials (23% of all streets), which carry through traffic.
- Areas near high-ranked streets have more households without a car (36% in the top 5%, 44% in the top 1%, and 29% overall). Track local burdens and consult residents. These aggregates cannot identify individual beneficiaries or drivers.
- The other party that pays is every school that does not get one of five cameras. The ranking makes that trade-off explicit and reproducible.

## 12. Decision log

Choices made along the way, so every team member can explain them.

| Topic | Choice |
|---|---|
| Benchmark | The city's formula applied mechanically, not the city's published list |
| Unit | Campus x street |
| Hours | All hours |
| Window | Next year |
| Weights | The city's 5 / 3 / 1 |
| Pandemic years | Kept, with year fixed effects |
| External data | OpenDataPhilly, SEPTA, ACS. PennDOT volumes removed |
| Metrics | MAE, RMSE, AUC, confusion matrix, sensitivity, specificity only |
| High-risk (for testing) | Actual score of 8 or more |
| Ranking test | Five annual review sites, plus top 1% and top 5% before de-duplication |
| Camera corridors | Kept in the model and the ranking, labelled |
| Pilot zones | Kept, labelled |
| Shortlist | One street per campus; no overlapping zones on the same street |
| School types | District K-8, district high, district special education (Widener only), charter, private / parochial. Contracted alternative programmes count as district schools by grade |
| Income groups | Terciles of tract median household income across all Philadelphia tracts (cut points $47,819 and $72,821); compare low and high |
| Moran's I | Non-overlapping neighbours |
| Equity comparisons | Low vs high income only; Widener excluded from school-type comparisons; "ranked" = citywide top 5% |
| "Who pays" | Descriptive only (no citation data) |
