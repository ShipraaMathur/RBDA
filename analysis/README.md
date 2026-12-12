# Weather, 911 Calls and Transportation in NYC: Analysis Pipeline

This folder runs the whole Group 3 project on NYU Dataproc. It downloads the
datasets that are not yet in HDFS, runs each owner's existing profiling and
cleaning MapReduce jobs, builds a joined borough-by-hour table in Hive, and
answers the research questions with queries that run in Trino (or Hive).

The dataset folders (`citibike-analytics/`, `weather-data/`, `nyc-911-data/`,
`mta-data/`) are not modified. The scripts here call their code as it is.

## Layout

```
analysis/
├── env.sh                    all paths and settings (override any with export)
├── run_all.sh                runs every step below in order
├── download_data.sh          only downloads the raw data into HDFS (no jobs)
├── pipelines/
│   ├── 00_check_cluster.sh   pre-flight checks (disk, tools, network, HDFS)
│   ├── 10_citibike.sh        Citi Bike: download, ingest, profile, clean
│   ├── 20_weather.sh         NOAA weather: scripts 01-07 in weather-data/
│   ├── 30_nypd_911.sh        NYPD 911: download, ingest, profile, clean
│   ├── 40_mta.sh             MTA subway: download, ingest, MapReduce jobs
│   ├── mta_ingest_linux.sh   Linux version of mta-data/scripts/ingest.sh
│   └── common.sh             shared helper functions
├── run_hive.sh               builds the Hive tables (hive/*.sql)
├── hive/                     HiveQL, steps 10-50
├── run_queries.sh            runs queries/*.sql, writes results/*.tsv
├── queries/                  analysis queries (same SQL runs in Trino and Hive)
├── make_figures.py           draws the report figures from results/ (needs matplotlib)
├── tests/                    known-answer test of the HiveQL and queries (run_tests.sh)
├── figures/                  report figures (PNG)
├── reference/                boroughs, weather stations, holidays
├── results/                  query results from Trino (TSV), committed for the report
├── results_hive/             the same queries run in Hive, for comparison
├── tableau/                  Tableau workbook, screenshot and notes on how it is built
└── logs/                     job logs from the full run on Dataproc (see logs/README.md)
```

## Running it on Dataproc

1. Clone the repository on the master node (https://dataproc.hpc.nyu.edu/ssh).
   Skipping Git LFS avoids downloading the 1.3 GB of 911 data files that are
   stored in LFS and not needed here.

   ```bash
   GIT_LFS_SKIP_SMUDGE=1 git clone https://github.com/ShipraaMathur/RBDA.git
   cd RBDA
   ```

2. Check the cluster. This prints free disk space, available tools, whether
   the node can reach each data source, and what is already in HDFS.

   ```bash
   bash analysis/pipelines/00_check_cluster.sh
   ```

3. Optionally, download first. `download_data.sh` fetches the raw data for
   all four datasets in parallel and loads it into HDFS without running any
   jobs. Each dataset has its own log, `analysis/logs/download_<dataset>.log`.

   ```bash
   nohup bash analysis/download_data.sh > analysis/logs/download.log 2>&1 &
   bash analysis/download_data.sh weather nypd     # or only some datasets
   ```

4. Run everything. Downloads already finished are skipped. The jobs take
   several hours, so run it in
   the background (or inside `tmux`) and follow the log:

   ```bash
   nohup bash analysis/run_all.sh > analysis/logs/run_all.log 2>&1 &
   tail -f analysis/logs/run_all.log
   ```

   Every dataset step skips work that already finished, so after a failure
   rerun the same command, or only the failed step:

   ```bash
   bash analysis/run_all.sh nypd          # steps: check citibike weather nypd mta hive queries
   ```

5. Read the results in `analysis/results/`, copy them to a laptop with
   `gcloud compute scp` or the SSH page download button, and commit them.

### Reusing data a teammate already processed

Each teammate's cleaned output already sits in their HDFS home. If they grant
read access (`hdfs dfs -chmod -R o+rx /user/<their login>/<folder>`, plus
`o+x` on `/user/<their login>`), point `env.sh` at it and skip that pipeline:

```bash
export NYPD_CLEAN=/user/tt3124_nyu_edu/nypd_cfs_clean
export WEATHER_CLEAN=/user/ns7105_nyu_edu/nyc-weather-profiling/clean
bash analysis/run_all.sh citibike mta hive queries
```

### When the cluster cannot reach a data source

NYPD needs nothing extra: when NYC Open Data does not answer, the step
downloads the owner's 24 monthly files from his GitHub repository instead
(`tenzin3/nyc-911-analytics`, `data/lfs/`) and checks every month's row count
against his download log. Set `NYPD_SOURCE=github` to use that copy directly.

For any other site that is unreachable, download that dataset on a laptop
with its owner's script, upload the files through the NYU
Data Ingest Console (https://dataproc.hpc.nyu.edu/ingest), and give the
bucket folder to the pipeline:

```bash
export NYPD_INGEST_URI=gs://nyu-dataproc-hdfs-ingest/<folder>
export MTA_INGEST_URI=gs://nyu-dataproc-hdfs-ingest/<folder>
```

For Citi Bike, upload the 13 zip files to `~/citibike_zips` as described in
`citibike-analytics/README.md`, step 3.

## What each dataset step runs

| Step | Download | Into HDFS | MapReduce jobs | Cleaned output used by Hive |
| --- | --- | --- | --- | --- |
| Citi Bike | `ingest/fetch_zips.sh` | `ingest/ingest_local_zips.sh` | `profile/run_profile.sh`, `clean/run_clean.sh` | `/user/<login>/citibike/clean/borough_hour` |
| Weather | `scripts/04` (01-03 with `REFRESH_MANIFEST=1`) | `scripts/05` | `scripts/06` profile, `scripts/07` clean | `/user/<login>/nyc-weather-profiling/clean` |
| NYPD 911 | `ingestion/download_nypd_cfs.sh`, or the owner's copies on GitHub | `hdfs dfs -put` | `profiling/`, `cleaning/` jobs | `/user/<login>/nypd_cfs_clean` |
| MTA | `mta_ingest_linux.sh` | `hdfs dfs -put` | `scripts/profile.sh`, `project.sh`, `aggregate.sh`, `clean.sh`, `validate.sh`, `quality.sh` | `/user/<login>/mta/clean` |

Notes:

- **NYPD.** The owner's run scripts contain his HDFS paths. The pipeline copies
  them into `analysis/work/` and changes only the `INPUT`, `OUTPUT`, `RAW` and
  `CLEAN` lines to the paths in `env.sh`.
- **MTA.** The MTA jobs were written for Hadoop local mode with Java 17 and
  Maven. The cluster runs Java 11 and Maven 3.8, which is too old for the MTA
  build settings, so the pipeline downloads JDK 17 and Maven 3.9 into
  `analysis/tools/` and runs the jobs on the master node as the owner's
  scripts define them. The original `ingest.sh` uses the macOS form of `date`,
  so `mta_ingest_linux.sh` reproduces it for Linux with the same files and row
  count checks. The cleaned table is then copied into HDFS. Peak local disk use
  is about 13 GB. `CLEAN_LOCAL=1` removes each intermediate folder once it is
  no longer needed.
- **Taxi** data is not part of this project. The joined table has room for
  it: add a `taxi_borough_hour` table in
  `hive/30_borough_hour.sql` and join it in `hive/50_analysis_table.sql`.

## Hive tables

`run_hive.sh` creates a database named `rbda_<login>` (set `HIVE_DB` to
change it) with data under `/user/<login>/rbda/`. All output tables are
external ORC tables, so Trino and Hive read them directly.

| Step | Table | Contents |
| --- | --- | --- |
| 10 | `src_citibike_hour`, `src_nypd_calls`, `src_weather_station_hour`, `src_mta_station_hour` | Tables over each cleaned output, no data copied |
| 10 | `ref_borough`, `ref_weather_station`, `ref_holiday` | Files from `reference/` |
| 20 | `dim_hour`, `dim_borough_hour` | Every local hour of 2023-2024 (17,542), times 5 boroughs (87,710) |
| 30 | `citibike_borough_hour`, `nypd_borough_hour`, `mta_borough_hour` | Each dataset counted per borough x local hour |
| 40 | `weather_station_hour`, `weather_city_hour`, `weather_borough_hour` | Weather per borough x hour with its category |
| 50 | `borough_hour_weather`, `baseline_normal`, `borough_hour_analysis` | Joined table, baselines, and the final table used by the queries and Tableau |

### Method

**Join key.** Borough and New York local date and hour. Citi Bike, NYPD and MTA
all record local time, and the weather cleaner already converts UTC to local
time. The 2:00 hour skipped by daylight saving time in March is not in the
calendar. The repeated 1:00 hour in November is one local hour in every
dataset, so the two weather readings for it are combined.

**Zero hours.** Every table is left-joined onto the full calendar, so an hour
with no trips or calls counts as 0 rather than being left out. Citi Bike is
NULL for Staten Island, which it does not serve.

**Weather per borough.** Each borough uses one station (`reference/borough.tsv`):
Manhattan uses Central Park, the Bronx and Queens use LaGuardia, Brooklyn uses
JFK, and Staten Island uses Newark, the closest station with full data. When
that station has no value for an hour, the mean of Central Park, LaGuardia and
JFK is used. `temp_source` and `precip_source` record which one was used.

**Weather categories.** Each borough-hour gets the first category that applies:

| Category | Rule (thresholds set in `env.sh`) |
| --- | --- |
| snowy | a snow present-weather code, or precipitation of at least 0.25 mm at or below 0 C |
| rainy | a rain, drizzle or thunderstorm code, or precipitation of at least 0.25 mm (0.01 in) |
| very_hot | temperature at or above 30 C (86 F) |
| very_cold | temperature at or below -5 C (23 F) |
| normal | all other hours with a temperature reading |
| missing | no temperature reading (left out of the results) |

**Matched baseline.** Extreme weather is tied to season and time of day: hot
hours are mostly summer afternoons, when Citi Bike is busy regardless, and
Citi Bike grew by about 26% from 2023 to 2024. Comparing a hot hour with the
yearly average would mix those effects into the weather effect. Each hour is
therefore compared with the average of normal-weather hours in the same
borough, year, month, day type (weekday, or weekend and holiday) and hour of
day. The percentage change reported for a category is

    100 x (total actual in the category / total expected from the baselines - 1)

so -25 means 25% fewer trips or calls than in comparable normal hours.

## Analysis results

`run_queries.sh` writes one tab-separated file per query to `results/`.

| File | Research question | Contents |
| --- | --- | --- |
| `q00_coverage.tsv` | (check) | Hours per category, weather source, dataset totals |
| `q01_category_summary.tsv` | Effect of rain, snow, heat and cold on each mode and on 911 calls | Average per hour and change from baseline, by category |
| `q02_by_borough.tsv` | Does the effect vary by borough? | Change by borough and category |
| `q03_by_day_part.tsv` | Does it vary by time of day? | Change by weekday or weekend, part of day (rush hours) and category |
| `q04_by_season.tsv` | Does it vary by season? | Change by season and category |
| `q05_precip_intensity.tsv` | Does heavier rain or snow matter more? | Light, moderate and heavy precipitation |
| `q06_temperature_bands.tsv` | Are extreme temperatures linked to more 911 calls? | 5 C temperature bands for dry hours |
| `q07_mode_shift.tsv` | Does weather shift travel between modes? | Citi Bike trips per 1,000 subway entries, actual vs. expected |
| `q08_correlations.tsv` | Correlations between weather and volumes | Pearson correlations, raw and against the baseline |
| `q09_daily_city.tsv` | (trend lines) | One row per day: totals, weather, change from baseline |
| `q10_days_biggest_citibike_drop.tsv` | (case studies) | The 25 days with the largest Citi Bike drop |
| `q11_days_biggest_911_rise.tsv` | (case studies) | The 25 days with the largest rise in public 911 calls |
| `q99_tableau_borough_hour.tsv` | (Tableau) | The full borough x hour table, 87,710 rows |

911 measures: `calls_total` (all cleaned calls), `calls_public` (calls not
initiated by officers, that is radio codes not starting with 75),
`calls_urgent` (priority CRITICAL or SERIOUS), `calls_medical` (ambulance
cases), `calls_vehicle_accident`, and `calls_outdoor` (call types located
OUTSIDE). `calls_public` is the closest measure to calls placed by the public.

The Tableau dashboard in [`tableau/`](tableau/) is built on
`q99_tableau_borough_hour.tsv`. Each row carries the weather, the actual
counts and the `*_expected` baseline values, so any of the charts above can be
rebuilt with filters.

To run the queries in Hive instead of Trino (the results go to `results_hive/`):

```bash
QUERY_ENGINE=hive bash analysis/run_queries.sh
```

## Settings

All settings are in `env.sh`. The most useful ones:

| Variable | Default | Purpose |
| --- | --- | --- |
| `CITIBIKE_HOURLY`, `WEATHER_CLEAN`, `NYPD_CLEAN`, `MTA_CLEAN` | your HDFS home | Cleaned inputs for Hive |
| `NYPD_INGEST_URI`, `MTA_INGEST_URI` | empty | Copy raw files from a gs:// folder instead of downloading |
| `NYPD_SOURCE` | `opendata` | `github` downloads the owner's monthly files from GitHub instead of the API |
| `HIVE_DB` | `rbda_<login>` | Hive database name |
| `HIVE_CMD` | `hive`, else Beeline | For example `beeline -u jdbc:hive2://localhost:10000 -n $(whoami)` |
| `TRINO_SERVER` | `http://localhost:8060` | Trino coordinator |
| `QUERY_ENGINE` | `trino` | `hive` to run the analysis queries in Hive |
| `HOT_C`, `COLD_C`, `RAIN_MM` | `30`, `-5`, `0.25` | Weather category thresholds |
| `FORCE` | `0` | `1` reruns a pipeline even if its output exists |
| `RUN_PROFILE` | `1` | `0` skips the profiling jobs |
| `CLEAN_LOCAL` | `0` | `1` deletes local raw copies once they are in HDFS |
| `SOCRATA_APP_TOKEN`, `SODA_APP_TOKEN` | empty | NYC and NY Open Data tokens, to avoid throttling |

After changing a threshold, rebuild from the weather step and rerun the
queries:

```bash
HOT_C=32 bash analysis/run_hive.sh 40 && bash analysis/run_queries.sh
```

## Limitations

- Hours are not independent: a storm affects many consecutive hours, so the
  number of hours in a category overstates how much independent evidence it
  holds. Treat small categories, such as very hot hours in one borough, with
  care.
- The baselines adjust for borough, year, month, day type and hour of day, but
  not for events (parades, marathons, outages), which can coincide with
  weather.
- Rain codes and amounts come from one station per borough. Summer showers can
  be local, so some hours may be labelled rainy in one part of a borough and
  dry in another.
- Subway ridership counts entries only, and the MTA data has no rows for hours
  with zero riders at a station (they count as 0 here).
- Taxi trips are not included, so the hypothesis that rain raises taxi
  demand cannot be tested.

## Troubleshooting

| Symptom | Response |
| --- | --- |
| `Some cleaned datasets are missing` | Run that dataset's step, point `env.sh` at a teammate's copy, or set `ALLOW_MISSING=1` |
| A download stops partway | Rerun the step. Finished months and files are skipped |
| Weather script 04 reports a size mismatch | `REFRESH_MANIFEST=1 bash analysis/run_all.sh weather` |
| MTA step cannot download Java or Maven | Check `00_check_cluster.sh`, section 5. Install JDK 17 in `analysis/tools/jdk-17` by hand, or set `JAVA_HOME` |
| `trino: command not found` | `QUERY_ENGINE=hive bash analysis/run_queries.sh`, or set `TRINO_CMD` |
| Hive permission errors on the database | Set `HIVE_DB` and `RBDA_WAREHOUSE` to a name and folder you own |
| `No space left on device` | `CLEAN_LOCAL=1`, then rerun the failed step |
