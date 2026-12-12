#!/usr/bin/env bash
# Shared settings for the analysis scripts. Every script in analysis/ sources
# this file. Override any value by exporting it before running a script, for
# example to reuse a teammate's cleaned 911 data instead of rebuilding it:
#   export NYPD_CLEAN=/user/tt3124_nyu_edu/nypd_cfs_clean

# Repository root (the folder that holds analysis/, citibike-analytics/, ...)
RBDA_REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export RBDA_REPO
export ANALYSIS_DIR="$RBDA_REPO/analysis"
export LOG_DIR="$ANALYSIS_DIR/logs"
export WORK_DIR="$ANALYSIS_DIR/work"      # scratch copies of job scripts (not committed)
export TOOLS_DIR="$ANALYSIS_DIR/tools"    # JDK 17 and Maven for the MTA jobs (not committed)

# HDFS home of whoever runs the scripts, e.g. /user/sam9907_nyu_edu
export HDFS_HOME="${HDFS_HOME:-/user/$(whoami)}"

# ---------------------------------------------------------------------------
# Cleaned output of each dataset pipeline. These are the inputs of the Hive
# step. The defaults are where the pipeline scripts in analysis/pipelines/
# write when you run them yourself.
# ---------------------------------------------------------------------------
# Citi Bike (citibike-analytics, clean stage 2): borough x hour TSV
export CITIBIKE_HOURLY="${CITIBIKE_HOURLY:-$HDFS_HOME/citibike/clean/borough_hour}"
# NOAA weather (weather-data, script 07): station x UTC hour TSV.
# The weather scripts use HDFS paths relative to the HDFS home.
export WEATHER_RAW="${WEATHER_RAW:-$HDFS_HOME/nyc-weather-profiling/raw}"
export WEATHER_CLEAN="${WEATHER_CLEAN:-$HDFS_HOME/nyc-weather-profiling/clean}"
# NYPD calls for service (nyc-911-data): 24 monthly CSVs in, 24 gzipped CSVs out
export NYPD_RAW="${NYPD_RAW:-$HDFS_HOME/nypd_cfs_raw}"
export NYPD_PROFILE="${NYPD_PROFILE:-$HDFS_HOME/nypd_cfs_profile}"
export NYPD_CLEAN="${NYPD_CLEAN:-$HDFS_HOME/nypd_cfs_clean}"
# MTA subway ridership (mta-data): monthly CSVs in, station x hour CSV out
export MTA_RAW="${MTA_RAW:-$HDFS_HOME/mta/raw}"
export MTA_CLEAN="${MTA_CLEAN:-$HDFS_HOME/mta/clean}"

# Optional: a gs:// folder that already holds a dataset's raw files, for
# example one uploaded through https://dataproc.hpc.nyu.edu/ingest. When set,
# the pipeline copies from there with distcp instead of downloading.
#   export NYPD_INGEST_URI=gs://nyu-dataproc-hdfs-ingest/tt3124_nypd_cfs
#   export MTA_INGEST_URI=gs://nyu-dataproc-hdfs-ingest/<folder>
export NYPD_INGEST_URI="${NYPD_INGEST_URI:-}"
# Where the NYPD step downloads the raw CSVs from when they are not in HDFS:
#   opendata  NYC Open Data API (the owner's download script). If the API does
#             not answer, the step switches to github automatically.
#   github    the 24 gzipped monthly CSVs the owner keeps in Git LFS in
#             https://github.com/tenzin3/nyc-911-analytics (data/lfs/)
export NYPD_SOURCE="${NYPD_SOURCE:-opendata}"
export NYPD_GITHUB_LFS="${NYPD_GITHUB_LFS:-https://media.githubusercontent.com/media/tenzin3/nyc-911-analytics/main/data/lfs}"
export NYPD_GITHUB_RAW="${NYPD_GITHUB_RAW:-https://raw.githubusercontent.com/tenzin3/nyc-911-analytics/main/data/lfs}"
export MTA_INGEST_URI="${MTA_INGEST_URI:-}"

# ---------------------------------------------------------------------------
# Hive and Trino
# ---------------------------------------------------------------------------
# Database for the analysis tables. A per-user default avoids clashing with
# other students on the shared metastore.
export HIVE_DB="${HIVE_DB:-rbda_$(whoami | tr -cd 'a-zA-Z0-9_')}"
# HDFS folder that holds the database, the reference tables and the analysis tables
export RBDA_WAREHOUSE="${RBDA_WAREHOUSE:-$HDFS_HOME/rbda}"

# How to run HiveQL. Leave empty to use the hive CLI if present, otherwise
# Beeline with HIVE_JDBC_URL. To force Beeline:
#   export HIVE_CMD="beeline -u jdbc:hive2://localhost:10000 -n $(whoami)"
export HIVE_CMD="${HIVE_CMD:-}"
export HIVE_JDBC_URL="${HIVE_JDBC_URL:-jdbc:hive2://localhost:10000}"

# How to run Trino. On Dataproc the Trino component listens on port 8060.
export TRINO_CMD="${TRINO_CMD:-trino}"
export TRINO_SERVER="${TRINO_SERVER:-http://localhost:8060}"
export TRINO_CATALOG="${TRINO_CATALOG:-hive}"
# Engine for the analysis queries: trino (default) or hive
export QUERY_ENGINE="${QUERY_ENGINE:-trino}"
# Where run_queries.sh writes its results: results/ for Trino, results_hive/ for Hive
if [ "$QUERY_ENGINE" = "hive" ]; then
  export RESULTS_DIR="${RESULTS_DIR:-$ANALYSIS_DIR/results_hive}"
else
  export RESULTS_DIR="${RESULTS_DIR:-$ANALYSIS_DIR/results}"
fi

# ---------------------------------------------------------------------------
# Weather categories (see hive/40_weather.sql)
# ---------------------------------------------------------------------------
export HOT_C="${HOT_C:-30}"         # very hot: temperature at or above 30 C (86 F)
export COLD_C="${COLD_C:--5}"       # very cold: temperature at or below -5 C (23 F)
export RAIN_MM="${RAIN_MM:-0.25}"   # rainy: 1-hour precipitation at or above 0.25 mm (0.01 in)

# ---------------------------------------------------------------------------
# Run behaviour
# ---------------------------------------------------------------------------
# FORCE=1 reruns a dataset pipeline even when its cleaned output already exists.
export FORCE="${FORCE:-0}"
# RUN_PROFILE=0 skips the profiling jobs (the cleaning jobs always run).
export RUN_PROFILE="${RUN_PROFILE:-1}"
# CLEAN_LOCAL=1 deletes local copies of raw downloads once they are safely in HDFS.
export CLEAN_LOCAL="${CLEAN_LOCAL:-0}"
