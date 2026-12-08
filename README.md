# Weather, 911 Calls and Transportation in NYC

Group 3, CSCI-GA.2436 Real-time and Big Data Analytics, NYU, Fall 2026

**Research question:** How do weather conditions affect the way New Yorkers travel and the frequency of 911 calls?

The project combines hourly NOAA weather observations with Citi Bike trips, MTA subway ridership and NYPD calls for service for 2023 and 2024. Every dataset is profiled and cleaned with MapReduce on the NYU Dataproc cluster, aggregated to a common borough by hour key, joined in Hive, and analysed with HiveQL and Trino.

## Team and datasets

| Dataset | Owner | Folder | Source |
| --- | --- | --- | --- |
| NOAA hourly weather (ISD) | Naveen Selvan Deepa (ns7105) | [`weather-data/`](weather-data/) | NOAA ISD on AWS |
| MTA subway hourly ridership | Yuhao Chen (yc9069) | [`mta-data/`](mta-data/) | data.ny.gov (`wujg-7c2s`) |
| NYPD calls for service (historic) | Tenzin Tsundue (tt3124) | [`nyc-911-data/`](nyc-911-data/) | NYC Open Data (`d6zx-ckhd`) |
| Citi Bike trip histories | Shipra Anil Mathur (sam9907) | [`citibike-analytics/`](citibike-analytics/) | citibikenyc.com (S3 bucket `tripdata`) |
| TLC yellow and green taxi trips | To be determined | Not yet included | nyc.gov/tlc |

The joint pipeline that downloads, processes and integrates all datasets is in [`analysis/`](analysis/).

## Research questions and hypotheses

1. How do rain, snow, heat and cold affect the hourly volume of Citi Bike, subway (and taxi) trips?
2. Do weather conditions shift travel demand between transportation modes?
3. Are extreme temperatures or severe precipitation associated with higher 911 call volume?
4. Does the effect vary by borough and time of day?

We expect precipitation to reduce Citi Bike and subway activity while increasing taxi demand, and extreme heat or cold to be associated with more 911 calls.

## Architecture

```mermaid
flowchart LR
  A[Data sources<br/>NOAA, NYPD, MTA, Citi Bike] --> B[HDFS raw<br/>NYU Dataproc]
  B --> C[MapReduce<br/>profile and clean<br/>one pipeline per dataset]
  C --> D[HDFS clean<br/>Hive external tables]
  D --> E[HiveQL<br/>borough x hour join<br/>and baselines]
  E --> F[Trino<br/>analysis queries]
  F --> G[Results TSV<br/>and Tableau]
```

## Data and processing summary

Figures are from each owner's documented runs, except where noted as from the joint run on Dataproc.

| Dataset | Raw data | Cleaning job | Cleaned output |
| --- | --- | --- | --- |
| Citi Bike | 79,410,195 trips in 90 CSV files (15.53 GB) | Python Hadoop Streaming: removes trips under 60 s or over 24 h, missing coordinates and duplicates; derives the borough from the start coordinates | 79,323,770 trips (0.11% removed), aggregated to 71,093 borough x hour rows |
| Weather | 527 annual station files, 2000-2024, stations near NYC (2,859,591,987 bytes, confirmed in HDFS in the joint run) | Java MapReduce: applies NOAA quality codes, keeps hourly report types, keeps the latest valid temperature and 1-hour precipitation per station and hour, converts UTC to New York time | 4,307,660 station x hour rows |
| NYPD 911 | 14,236,236 calls in 24 monthly CSV files (4.8 GB) | Python Hadoop Streaming: validates dates and boroughs, normalizes text and timestamps, removes duplicate event IDs, flags officer-initiated calls | 13,787,725 calls in 24 gzipped monthly files (448,207 duplicates and 304 rows without a borough removed) |
| MTA subway | 52,597,926 rows for 2023-2024 (7.5 GB) | Java MapReduce in Hadoop local mode: projects 8 columns, aggregates to station x hour, normalizes borough codes and station IDs, validates every row, reports duplicates and missing hours | 7,654,276 station x hour rows, 0 rejected by validation (554.9 MB in HDFS after the joint run) |

Each folder's README describes its pipeline, cleaning rules and profiling results in detail.

## Joint analysis pipeline (`analysis/`)

The `analysis/` folder runs the whole project from a fresh clone on the Dataproc master node. It does not modify any dataset folder; it calls each owner's scripts and MapReduce code as written. Full instructions are in [`analysis/README.md`](analysis/README.md).

| Step | Script | What it does |
| --- | --- | --- |
| Check | `pipelines/00_check_cluster.sh` | Disk, HDFS space, tools, network access to each source, existing HDFS outputs |
| Download | `download_data.sh` | Downloads all raw data in parallel and loads it into HDFS without running jobs |
| Citi Bike | `pipelines/10_citibike.sh` | Download, ingest, profile and clean with `citibike-analytics/` |
| Weather | `pipelines/20_weather.sh` | Scripts 01-07 in `weather-data/` |
| NYPD 911 | `pipelines/30_nypd_911.sh` | Download, ingest, profile and clean with `nyc-911-data/` |
| MTA | `pipelines/40_mta.sh` | Download, ingest and the six MapReduce jobs in `mta-data/` |
| Hive | `run_hive.sh` | Builds the borough x hour analysis tables (`hive/*.sql`) |
| Queries | `run_queries.sh` | Runs the analysis queries in Trino (or Hive) and saves results to `analysis/results/` |
| All | `run_all.sh` | Runs every step in order, skipping work that is already finished |

### Integration method

- **Join key.** Borough and New York local date and hour. Citi Bike, NYPD and MTA record local time; the weather cleaner converts UTC to local time. The calendar has 17,542 local hours (the 2:00 hour skipped by daylight saving time in March is excluded), giving 87,710 borough-hours.
- **Zero hours.** Every dataset is left-joined onto the full calendar, so an hour with no trips or calls counts as 0. Citi Bike is left empty for Staten Island, which it does not serve.
- **Weather per borough.** Each borough uses its nearest station with complete data: Central Park (Manhattan), LaGuardia (Bronx and Queens), JFK (Brooklyn) and Newark (Staten Island). When that station has no reading for an hour, the mean of Central Park, LaGuardia and JFK is used.
- **Weather categories.** Each borough-hour is labelled, in this order of priority: snowy (snow present-weather code, or at least 0.25 mm of precipitation at or below 0 C), rainy (rain, drizzle or thunderstorm code, or at least 0.25 mm), very hot (at or above 30 C), very cold (at or below -5 C), or normal. The thresholds are configurable in `analysis/env.sh`.
- **Matched baseline.** Extreme weather is tied to season and time of day, and Citi Bike grew by about 26% from 2023 to 2024. Each hour is therefore compared with the average of normal-weather hours in the same borough, year, month, day type (weekday, or weekend and holiday) and hour of day. Effects are reported as the percentage change from this baseline.
- **911 measures.** All cleaned calls; calls from the public (not officer-initiated); urgent calls (critical or serious priority); medical calls (ambulance cases); vehicle accidents; and calls about outdoor incidents.

### Analysis queries

| Query | Question |
| --- | --- |
| `q00_coverage` | Data coverage and weather sources per category |
| `q01_category_summary` | Effect of each weather category on Citi Bike, subway and 911 calls |
| `q02_by_borough` | Variation by borough |
| `q03_by_day_part` | Variation by time of day and weekday or weekend |
| `q04_by_season` | Variation by season |
| `q05_precip_intensity` | Light, moderate and heavy rain and snow |
| `q06_temperature_bands` | Temperature and 911 calls (5 C bands) |
| `q07_mode_shift` | Shift between Citi Bike and subway |
| `q08_correlations` | Correlation of temperature and precipitation with each volume |
| `q09_daily_city` | Daily citywide series for trend lines |
| `q10_days_biggest_citibike_drop`, `q11_days_biggest_911_rise` | Notable days for case studies |
| `q99_tableau_borough_hour` | Full borough x hour table for Tableau |

### Validation

The HiveQL and the analysis queries were run end to end on two years of synthetic data in the exact formats of the four cleaned datasets, with known weather effects built in. Every borough-hour received the expected weather category, all dataset totals reconciled, and the measured effects matched the built-in ones (for example, a Citi Bike change of -39.8% in rain against a built-in -40%). The pipeline scripts were also tested against the owners' scripts with stand-in Hadoop, Hive and Trino commands.

## Running on NYU Dataproc

```bash
GIT_LFS_SKIP_SMUDGE=1 git clone https://github.com/ShipraaMathur/RBDA.git
cd RBDA
bash analysis/pipelines/00_check_cluster.sh
nohup bash analysis/run_all.sh > analysis/logs/run_all.log 2>&1 &
```

Progress is logged to `analysis/logs/run_all.log`. Rerunning the same command after a failure continues from the step that failed.

## Problems solved on the shared cluster

| Problem | Cause | Resolution |
| --- | --- | --- |
| NYPD download failed | NYC Open Data API returned HTTP 503 | The pipeline falls back to the owner's 24 monthly files in Git LFS ([tenzin3/nyc-911-analytics](https://github.com/tenzin3/nyc-911-analytics)) and checks each month's row count against his download log (January 2023: 646,307 rows in both) |
| MTA download script failed on Linux | `mta-data/scripts/ingest.sh` uses the macOS form of `date` | `analysis/pipelines/mta_ingest_linux.sh` performs the same per-day download and row-count check on Linux |
| MTA jobs could not be built | They need Java 17 and Maven 3.9; the cluster has Java 11 and Maven 3.8.7, whose default compiler plugin ignores the Java 17 setting | JDK 17 and Maven 3.9.9 are installed into `analysis/tools/` for the MTA step only |
| MTA jobs failed with `chmod: cannot access .../.staging` | Hadoop local mode stages every user's jobs under `/tmp/hadoop/mapred/staging` (MAPREDUCE-6909), which another user owned on the shared master node | The MTA scripts run with a per-user staging folder (`mapreduce.jobtracker.staging.root.dir`) |
| Hive step failed with `ParseException ... extraneous input ';'` | The Hive CLI misreads a double quote inside single quotes when splitting a file into statements | Removed the redundant CSV quote setting, which matches the OpenCSVSerde default |

## Status

- [x] Raw data for all four datasets in HDFS
- [x] Profiling and cleaning with MapReduce for Citi Bike, weather, NYPD and MTA
- [x] Analysis pipeline (`analysis/`): Hive model, baselines, Trino queries
- [ ] Hive tables and query results from the full data
- [ ] Tableau dashboard
- [ ] Taxi dataset
- [ ] Final report

## Results

To be added after the analysis run. This section will summarize:

- The change in Citi Bike trips, subway ridership and 911 calls in rainy, snowy, very hot and very cold hours (`q01`)
- Differences by borough, time of day and season (`q02` to `q04`)
- Dose-response for precipitation intensity and temperature (`q05`, `q06`)
- Evidence of a shift between modes (`q07`) and the correlations (`q08`)
- Notable storm and heat days (`q10`, `q11`)
- A link to the Tableau dashboard

## Limitations

- Taxi trips are not yet included, so the hypothesis that rain raises taxi demand cannot be tested yet.
- Consecutive hours of the same storm are not independent observations, so small categories should be read with care.
- The baselines adjust for borough, year, month, day type and hour of day, but not for events such as parades, marathons or service outages.
- Weather is measured at one station per borough, so short local showers may be labelled differently from conditions elsewhere in the borough.
- Subway data counts entries only, and hours with zero entries at a station are not recorded by the MTA (they count as 0 here).
