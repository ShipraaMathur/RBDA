# Logs from the full run on NYU Dataproc

These logs come from the full run of the pipeline on the Dataproc master node in December 2026. They back up the counts in the project README. Rerunning a step overwrites its log.

| File | Step | What to look for |
| --- | --- | --- |
| `weather_profile.log`, `weather_clean.log` | Weather MapReduce jobs (`weather-data/scripts/06`, `07`) | Job counters, 4,307,660 station-hours written |
| `nypd_profile.log`, `nypd_profile_results.tsv` | NYPD profiling job | 14,236,236 rows read, value counts per column |
| `nypd_clean.log`, `nypd_clean_summary.txt` | NYPD cleaning job | 13,787,725 rows written, 448,207 duplicates and 304 rows without a borough dropped |
| `mta_profile.log` | MTA profiling job | 52,597,926 raw rows |
| `mta_project.log`, `mta_aggregate.log` | MTA projection and station x hour aggregation | 52,597,926 rows in, 0 bad rows (the projection job prints nothing, so its log is empty) |
| `mta_clean.log`, `mta_validate.log` | MTA cleaning and validation | 7,654,276 rows written, all valid |
| `mta_quality.log`, `mta_quality_report.txt` | MTA quality report | Duplicates, missing hours and station gaps |
| `run_all.log` | Hive steps 10 to 50 (`analysis/run_hive.sh`) | Row counts (17,542 hours, 87,710 borough-hours) and the totals check: 79,321,011 Citi Bike trips, 2,374,859,865 subway entries, 13,787,725 calls |
| `hive_10_sources.log` to `hive_50_analysis_table.log` | Hive output for each step | |
| `query_q00_coverage.log` to `query_q99_tableau_borough_hour.log` | Trino client output for each analysis query | Results are in `analysis/results/` |

The Citi Bike data was cleaned before this run with the same `citibike-analytics/` jobs, so it has no log here. Its counters are in `citibike-analytics/results/clean_summary.txt`.

`run_all.log` ends with an error because `run_queries.sh` was not yet on the cluster when that run reached the queries step. The queries were then run on their own with `bash analysis/run_queries.sh`, which wrote the `query_*.log` files.
