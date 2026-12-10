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
| Figures | `make_figures.py` | Draws the report figures from the results into `analysis/figures/` (`python3 analysis/make_figures.py`, needs matplotlib) |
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

Two independent checks, both reproducible from this repository:

- **Known-answer test** ([`analysis/tests/`](analysis/tests/)). `bash analysis/tests/run_tests.sh` generates two years of synthetic data in the exact formats of the four cleaned datasets, with weather effects planted in (for example, rain cuts Citi Bike trips by 40%). It runs the unchanged HiveQL and analysis queries on that data with a local Spark session, and compares the results with the planted answer. All 18 checks pass: every one of the 87,710 borough-hours gets the same weather category as an independent implementation of the rules, no trips, entries or calls are lost or double-counted, and every measured effect is within 3 percentage points of the planted one (rain: Citi Bike -39.8% against a planted -40%). This test covers the HiveQL and the queries. It uses Spark SQL in place of the Hive and Trino services and does not cover the MapReduce cleaning jobs.
- **Full run on Dataproc** ([`analysis/logs/`](analysis/logs/)). The cleaning jobs reproduced each owner's documented counts exactly (NYPD: 14,236,236 rows read and 13,787,725 written; MTA: 7,654,276 station-hours with none rejected; weather: 4,307,660 station-hours). After the join, the totals match the cleaned data (79,321,011 Citi Bike trips in the four boroughs it serves, after dropping 2,759 Jersey City and Hoboken trips; 13,787,725 calls; 2,374,859,865 subway entries), and the analysis queries return the same results in Trino and in Hive.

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
| Every Trino query failed with `Table ... does not exist` | The `trino` command on NYU Dataproc always uses a schema named after the login and ignores `--schema` | The query runner writes the table name in full (`hive.rbda_<login>.borough_hour_analysis`) before sending each query |

## Status

- [x] Raw data for all four datasets in HDFS
- [x] Profiling and cleaning with MapReduce for Citi Bike, weather, NYPD and MTA
- [x] Analysis pipeline (`analysis/`): Hive model, baselines, Trino queries
- [x] Hive tables and query results from the full data (Trino and Hive agree)
- [x] Report figures (`analysis/figures/`)
- [ ] Tableau dashboard (handoff notes in [`analysis/TABLEAU.md`](analysis/TABLEAU.md))
- [ ] Taxi dataset
- [ ] Final report

## Results

Every percentage below compares an hour with normal-weather hours in the same borough, year, month, day type and hour of day, so it reflects the weather rather than the season, the time of day or the growth of Citi Bike. The result files are in [`analysis/results/`](analysis/results/) (from Trino) and [`analysis/results_hive/`](analysis/results_hive/) (the same queries in Hive, which give identical numbers).

### Weather in 2023-2024 (`q00`, `q09`)

| Category | Borough-hours | Share | Average conditions |
| --- | --- | --- | --- |
| Normal | 75,084 | 85.6% | 14.3 C |
| Rainy | 9,072 | 10.3% | 13.0 C, 1.29 mm per hour |
| Very hot (30 C or above) | 2,021 | 2.3% | 31.5 C |
| Snowy | 877 | 1.0% | 0.8 C, 0.41 mm per hour |
| Very cold (-5 C or below) | 631 | 0.7% | -7.4 C |
| Missing (no reading) | 25 | 0.03% | Excluded |

98% of borough-hours have temperature and precipitation from their own station. Both winters were mild: Central Park recorded snow on 24 days and very cold hours on 12 days, against very hot hours on 66 days. The snowy and very cold results therefore rest on a small number of storms and cold snaps.

### Main effects (`q01`)

| Category | Citi Bike | Subway | All 911 calls | Public 911 calls | Medical calls | Vehicle accidents | Outdoor incidents |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Rainy | **-49.7%** | -3.9% | -1.8% | -3.5% | -2.0% | **+9.6%** | **-19.5%** |
| Snowy | **-48.1%** | -7.0% | -3.7% | -5.9% | -4.6% | +4.4% | **-21.4%** |
| Very hot | -2.0% | -0.6% | +1.2% | +1.6% | **+8.0%** | +6.1% | 0.0% |
| Very cold | **-48.4%** | -8.0% | +0.2% | -1.0% | -3.4% | +4.2% | **-20.2%** |

- **Rain, snow and cold halve Citi Bike use.** Casual riders are more sensitive than members (rain: -60.7% against -47.0%; cold: -65.9% against -45.6%).
- **Heat barely affects cycling.** Very hot hours show only -2.0% fewer trips, and weekday morning peak trips are slightly up (+3.5%).
- **The subway is resilient.** Ridership falls by only 4% in rain and 7% to 8% in snow and cold, so most subway trips are made regardless of the weather.
- **Total 911 volume hardly changes, but its mix does.** Rain, snow and cold cut calls about outdoor incidents by about 20% and raise vehicle accident calls. Very hot hours raise medical (ambulance) calls by 8.0%.

![Change in Citi Bike, subway and public 911 calls by weather category](analysis/figures/fig1_weather_effects.png)

![Change in each kind of 911 call by weather category](analysis/figures/fig2_911_call_mix.png)

### Precipitation intensity (`q05`)

| Rain intensity | Borough-hours | Citi Bike | Subway | Vehicle accidents |
| --- | --- | --- | --- | --- |
| Drizzle (rain code, no measurable amount) | 3,152 | -31.4% | -2.0% | +2.6% |
| Light (under 2.5 mm per hour) | 4,557 | -52.4% | -4.0% | +10.3% |
| Moderate (2.5 to 7.6 mm) | 1,081 | -72.7% | -5.4% | +23.4% |
| Heavy (7.6 mm or more) | 281 | -76.7% | -15.1% | +24.0% |

The effect grows with intensity: heavier rain removes more bike trips, starts to reduce subway use, and more than doubles the rise in vehicle accident calls.

![Change in Citi Bike, subway and vehicle accident calls by rain intensity](analysis/figures/fig3_rain_intensity.png)

![Daily precipitation against the daily change in Citi Bike trips](analysis/figures/fig4_daily_rain_citibike.png)

### Temperature (`q06`, dry hours only)

Citi Bike trips fall steadily as it gets colder: -4.3% at 5 to 10 C, -8.7% at 0 to 5 C, -22.6% at -5 to 0 C and about -50% below -10 C. Between 10 C and 30 C ridership is at or slightly above the baseline. Medical calls are flat until 30 C and rise by 8.1% in the 30 to 35 C band.

![Change in Citi Bike trips and medical calls by temperature band](analysis/figures/fig5_temperature.png)

### Mode shift (`q07`)

| Category | Citi Bike trips per 1,000 subway entries | Expected from the baselines |
| --- | --- | --- |
| Rainy | 18.0 | 34.4 |
| Snowy | 11.3 | 20.3 |
| Very hot | 42.9 | 43.5 |
| Very cold | 13.7 | 24.4 |

In rain, the ratio of bike trips to subway entries falls to 49% to 62% of its expected value in every borough. Riders move away from bikes far more than from the subway. Whether some of them switch to taxis cannot be tested until the taxi data is added.

![Citi Bike trips per 1,000 subway entries in rainy hours, actual against expected](analysis/figures/fig6_mode_shift.png)

### Borough, time of day and season (`q02`, `q03`, `q04`)

- **Borough.** Citi Bike in Manhattan is the most rain-sensitive (-52.1%) and in the Bronx the least (-41.7%). Manhattan subway ridership barely moves in rain (-2.4%), while the Bronx and Staten Island drop most in cold (-10.7% and -10.5%). The rise in medical calls during heat is largest on Staten Island (+12.6%) and in Manhattan (+9.9%), and the rise in vehicle accidents during rain is largest in Manhattan (+14.3%).
- **Time of day.** Commuting trips are the least weather-sensitive: in rain, weekday morning peak Citi Bike trips fall by 41.2%, against 61.5% for weekend and holiday middays. Subway ridership falls by 2% to 4% on weekdays in rain, against 7% to 10% on weekends and holidays.
- **Season.** Rain reduces Citi Bike most in the fall (-58.0%) and spring (-53.4%) and least in summer (-39.6%). The few very hot spring hours (84) show 18.8% more Citi Bike trips than normal, which suggests that unusually warm spring days draw riders out.

![Change in Citi Bike and subway use by borough and weather category](analysis/figures/fig7_boroughs.png)

![Change in Citi Bike and subway use in rain by time of day, weekday against weekend](analysis/figures/fig8_rain_time_of_day.png)

### Correlations (`q08`)

Against the baseline, Citi Bike trips correlate with rainy hours at -0.47, with precipitation amount at -0.33 and with temperature at +0.21. All baseline-adjusted correlations for subway ridership and 911 calls are weak (absolute values below 0.1), which matches the small percentage changes above.

### Notable days (`q10`, `q11`)

- The largest weather-driven Citi Bike drops were on rainy days: 29 April 2023 (64.9 mm, -80%), 3 April 2024 (-77%), 23 March 2024 (93.1 mm, -75%) and the September 2023 storms. On 29 September 2023, when 138.8 mm of rain caused flash flooding that disrupted subway service, Citi Bike fell by 65% and the subway by 36%.
- Some days on the list are holidays rather than weather events (24 and 25 December and Thanksgiving week). Holiday travel differs from the weekend hours they are compared with, and 24 December and the day after Thanksgiving are not federal holidays, so they are compared with ordinary weekdays.
- The days with the most public 911 calls above the baseline are mostly Fridays and Saturdays without unusual weather. The baselines pool Monday to Friday, and Saturday with Sunday, so day-of-week variation shows up here. It has little effect on the weather comparisons, because each weather category occurs across all days of the week.

### Hypotheses

| Hypothesis | Result |
| --- | --- |
| Precipitation reduces Citi Bike activity | **Supported.** About -50% in rain and snow, up to -77% in heavy rain |
| Precipitation reduces subway activity | **Supported, but the effect is small.** -4% in rain, -15% in heavy rain |
| Precipitation increases taxi demand | Not yet tested (taxi data not included) |
| Extreme heat is associated with more 911 calls | **Partly supported.** Total calls +1.2%, but medical calls +8.0% |
| Extreme cold is associated with more 911 calls | **Not supported.** Total calls +0.2%, public calls -1.0% |
| Effects vary by borough and time of day | **Supported.** Manhattan cycling and weekend leisure trips are the most weather-sensitive |

## Limitations

- Taxi trips are not yet included, so the hypothesis that rain raises taxi demand cannot be tested yet.
- Consecutive hours of the same storm are not independent observations, so small categories should be read with care.
- The baselines adjust for borough, year, month, day type and hour of day, but not for events such as parades, marathons or service outages.
- Weather is measured at one station per borough, so short local showers may be labelled differently from conditions elsewhere in the borough.
- Subway data counts entries only, and hours with zero entries at a station are not recorded by the MTA (they count as 0 here).
