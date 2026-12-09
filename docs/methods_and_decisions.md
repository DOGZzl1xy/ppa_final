# Methods and decisions

Source material for the write-up and the pitch. Every number here comes from the scripts in this repository; the table that holds it is named in brackets (all under `outputs/tables/`).

## 1. The decision

The proposed annual review lets OTIS and partners compare school streets across the city. [Philadelphia Code §12-3403](https://codelibrary.amlegal.com/codes/philadelphia/latest/philadelphia_pa/0-0-0-286383) lists seven specific school-zone segments and allows up to five active at once. A high citywide rank calls for review. Expanding eligibility requires separate authorization. The ordinance does not require annual turnover.

The [March 2025 methods memo, pp. 1 and 3](city_ASE_school_zones_memo_2025-03.pdf) informs the 5/3/1 weights, 800 ft reach and 50 ft crash distance. Our five-year school-window benchmark approximates one scoring step on our own geometry. It excludes July and August and omits manual edits and the other considerations behind the final selections. The authorized list is not a ground-truth outcome.

## 2. The product

A ranking of school-zone streets by **expected school-hour crash score next year**.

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
- We tried the campus as the unit first. It ranks campuses equally well but cannot say which street [`models_tried_campus_unit.csv`].

## 4. Outcome and coverage

We count reported crashes on weekdays **from 07:00 to 15:59, excluding July and August**. Records with unknown hour cannot enter this window. It approximates school activity and includes some holidays and closures. The data do not establish each school's bell times, enforcement hours or whether students were involved.

| Scored category | Annual mean across street units, 2023–25 | Street-years with zero |
|---|---:|---:|
| Killed or seriously injured (KSI) | 42 | 97.7% |
| Pedestrian | 179.7 | 91.2% |
| Speeding-related | 47 | 97.5% |

We apply **5 × KSI + 3 × pedestrian + 1 × speeding-related** to both predicted and observed counts. Section 1 gives the policy source for the weights. Categories can overlap. Points represent weighted reported burden. They cannot be read as unique crashes, expected lives saved or individual risk. Speeding is an officer-coded factor. Near misses, unreported crashes and people avoiding unsafe streets are missing.

`02_clean_crashes.R` uses one source per year to avoid duplicates across rolling releases. It takes 2013–17 from Vision Zero, 2018 from the 2018–22 release, 2019–20 from 2019–23 and 2021–25 from 2021–25. The 2020–24 release lacked times for most 2020 records. The cleaning step dropped eight invalid coordinates. See `outcome_sparsity.csv` and `figures/crash_trends.png`. The citywide chart includes roads beyond campus frontages.

## 5. Model

Three Poisson regressions estimate next year's counts separately. We combine their expected values at full precision before ranking. The primary model uses school-hour targets and school-hour history for the corresponding crash type on that street. The comparator uses all hours for both. Both retain broader all-day context to help estimate sparse outcomes. See `scripts/_model_spec.R`.

Year effects allow citywide shifts in each category. Predictions reuse the latest fitted year's effect. We retain 2020–21. Omitting those training targets removed 29% of training rows, changed school-event AUC from 0.8045 to 0.8030 and left all 15 annual selections unchanged as sets. Lagged predictors can still include pandemic years. The 2026 forecast uses 2023–25 crash history.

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

## 8. Evaluation and 2026 sensitivity

**Five annual reviews.** Each year we sort all 1,826 units and take one street per campus, skipping overlaps on the same named street. A school may return next year. A hit is a selected street-year with a positive observed school-hour score. Of 5,478 test rows, 605 (11.0%) qualified. Both models and both five-year trailing sums face the same outcome. Points measure burden even when several methods have the same hit count.

| Method | Hits in 2023 / 2024 / 2025 | Points in 2023 / 2024 / 2025 | Total hits | Total points | Citywide AUC |
|---|---|---|---:|---:|---:|
| School-hour model | 2 / 4 / 4 | 4 / 33 / 24 | 10/15 | 61 | 0.8045 |
| All-hours model | 2 / 4 / 3 | 4 / 29 / 12 | 9/15 | 45 | 0.8053 |
| School-hour history | 3 / 4 / 5 | 23 / 22 / 33 | 12/15 | 78 | 0.7177 |
| All-hours history | 2 / 3 / 3 | 9 / 23 / 11 | 8/15 | 43 | 0.7718 |

The two models found one KSI occurrence each across their picks. The school-hour model captured 17 pedestrian and five speeding-related occurrences versus 12 and four. Twelve of the 16 additional points came from 2025. Annual refitting preserved both models' three-year totals. Reversing the unit-ID tie break reduced school-hour history to 11 hits and 71 points. It still led at five picks. Sites can recur and the sample is small.

At school-hour thresholds of 3, 5, 8 and 11 points, the school-hour model had 9, 6, 3 and 2 hits, versus 8, 5, 1 and 1 for the comparator. The legacy all-day threshold of 8 is reported separately. It answers a different question. See `top5_selected.csv`, `top5_summary.csv` and `models_tried_school_hours.csv`.

**Wider screens.** With the same selection rules, the school-hour model captured 188 points in 54 selections at 18 sites per year and 589 in 273 at 91 sites. The all-hours model captured 187 and 586. School-hour history captured 160 and 438. See `replay_by_capacity.csv`. The separate top 1% and 5% confusion matrices in `ranking_test_*.csv` rank individual units before de-duplication, as does the equity analysis.

**Error and calibration.** Mean predicted school-hour score was 0.431 against 0.436 observed. The highest predicted decile averaged 1.804 predicted and 1.737 observed. MAE was 0.646 and RMSE 1.350 against 0.661 and 1.544 for a three-year school-hour average. The two models predict different count scales, so we compare their rankings on shared outcomes and omit cross-scale errors. MAPE is undefined at zero. See `accuracy_by_outcome.csv` and `calibration_score.csv`.

**Spatial checks.** Leaving out each council district during 2016–22 gave weighted MAE 0.711 against 0.706 in sample. We average test residuals by street and use the five nearest neighbours whose counting zones do not overlap it. Moran's I was 0.034 for observed scores (one-sided p = 0.005) and 0.001 for residuals (p = 0.456). This test found little evidence of remaining positive spatial clustering. See `spatial_cv_by_council_district.csv`, `cv_summary.csv` and `morans_i.csv`.

**2026 shortlist.** The models share four of five sites. Roman Catholic High School on Vine St ranks fourth in the school-hour list and sixth in the all-hours list. High School of the Future on W Girard Ave moves from fifth in the all-hours list to sixth. Equal weights and 5/3/3 retain all five school-hour picks. Doubling the KSI weight to 10 retains four. Ranking per 1,000 ft retains four of five and five of ten. Total points remain primary because review targets total burden. Parallel centerlines can inflate measured length. See `forecast_windows.csv`, `forecast_scenarios.csv` and `forecast_overlap.csv`. Blank ranks indicate a unit skipped by that shortlist's rules.

## 9. Alternatives

`models_tried.csv` compares the same held-out years. Own-category history alone gave AUC 0.679. Removing bus activity gave 0.802, adding neighbourhood effects 0.802 and dropping year effects 0.805. A two-part model slightly improved AUC to 0.806 and RMSE to 1.348 but required twice as many fits. We retained the simpler count model with year effects. In a separate campus-level test using the 95th percentile of observed campus scores, campus and summed street predictions gave AUCs of 0.786 and 0.785. The street model also identifies the frontage. See `models_tried_campus_unit.csv`.

## 10. Limitations and safeguards

Check actual school schedules, recent interventions, crossing demand and legal boundaries before taking action. Corridor labels reflect an October 2025 snapshot and cannot establish activation dates. Record start and end dates because interventions can change observed crashes and therefore future predictors. A falling score alone cannot establish whether removal is safe. No part of the replay estimates the causal effect of enforcement.

## 11. Who wins, who loses

The annual top 5% includes 91 street units before de-duplication. A miss is an unflagged positive school-hour score. A false alarm is a flagged zero. Their denominators are all positives and all zeros within each group, respectively.

| Group | Miss rate | False-alarm rate | Mean prediction minus observed | MAE |
|---|---:|---:|---:|---:|
| Low-income tract | 76.1% | 3.77% | +0.039 | 0.742 |
| High-income tract | 77.3% | 1.47% | −0.032 | 0.520 |
| District K–8 | 89.5% | 1.58% | −0.023 | 0.589 |
| District high | 64.7% | 4.02% | +0.025 | 0.733 |

The largest school-type miss rate is at district K–8 schools. Low-income tracts have a higher false-alarm rate than high-income tracts. They account for 42.6% of street units and 51.6% of the forecast's top 5%. Compared with school-hour history, 123 street-years enter this group and 123 leave. Positive outcomes occur in 52.8% of entrants and 21.1% of exits. The 2026 top 20 after de-duplication include nine low-, four middle- and seven high-income locations across eight council districts.

Income uses Philadelphia tract median household income terciles ($47,819 and $72,821). ACS uncertainty crosses a cutoff for 279 of 456 campuses. See the restricted comparison in `equity_errors_by_group.csv`. We exclude the single special-education campus from school-type comparisons. Differences in reporting and severity cannot be separated with these data. Nearly 97% of the top 5% are on arterials. Without citation data we cannot tell who would pay fines. See the remaining `equity_*.csv` tables.

## 12. Decision log

Keep the school-hour model for next-year forecasts because the target matches the research question and the five-site replay favours it over the all-hours model. Retain all hours as a robustness check. Always report the five-year school-hour benchmark alongside the forecast. It performed best at five picks, while the model ranked the wider city more effectively. Refresh all rankings annually and review disagreements before prioritising sites.
