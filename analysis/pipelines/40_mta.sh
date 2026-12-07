#!/usr/bin/env bash
# MTA subway hourly ridership: download, load the raw files into HDFS, run the
# existing MapReduce jobs in mta-data/, and load the cleaned station x hour
# table into HDFS for Hive.
#
#   raw CSVs   -> mta-data/data/mta_YYYY-MM.csv  (Socrata API, one request per day)
#   HDFS raw   -> $MTA_RAW
#   jobs       -> mta-data/data_projected, data_hourly, data_clean, data_valid, data_quality
#   HDFS clean -> $MTA_CLEAN  (data_valid part files: one row per station per hour)
#
# The MTA jobs were written to run in Hadoop local mode with Java 17 and
# Maven (see mta-data/README.md). The cluster's default Java is 11, so a JDK
# 17 and Maven are placed in analysis/tools/ when needed, and the jobs run on
# the master node exactly as the owner's scripts define them.
#
# Disk: the raw CSVs are about 7.5 GB and the projected copy about 5 GB.
# CLEAN_LOCAL=1 deletes each intermediate folder once the next step is done.
#
# Usage: bash analysis/pipelines/40_mta.sh
set -o pipefail
. "$(dirname "$0")/common.sh"
src="$RBDA_REPO/mta-data"
[ -d "$src" ] || die "mta-data/ not found"

if hdfs_done "$MTA_CLEAN" && [ "$FORCE" != "1" ]; then
  log "MTA station x hour table already exists: $MTA_CLEAN (set FORCE=1 to rebuild)"
  exit 0
fi

ensure_jdk17_and_maven
cd "$src" || exit 1
mkdir -p data

# A step is skipped when its output folder already has _SUCCESS (Hadoop local
# mode writes one), unless FORCE=1.
step_done() { [ "$FORCE" != "1" ] && [ -f "$1/_SUCCESS" ]; }

# 1. Raw monthly CSVs (24 files)
local_done=$(ls data/mta_*.csv.done 2>/dev/null | wc -l)
if [ "$local_done" -lt 24 ] && ! step_done data_hourly; then
  if [ -n "$MTA_INGEST_URI" ]; then
    log "Copying raw MTA files from $MTA_INGEST_URI"
    hdfs dfs -mkdir -p "$MTA_RAW"
    hadoop distcp -update "$MTA_INGEST_URI" "$MTA_RAW" || die "distcp failed"
    hdfs dfs -get -f "$MTA_RAW"/mta_*.csv data/ || die "could not copy the raw files from HDFS"
    for f in data/mta_*.csv; do touch "$f.done"; done
  else
    log "Downloading MTA ridership for 2023-2024 (24 months, about 7.5 GB)"
    bash "$ANALYSIS_DIR/pipelines/mta_ingest_linux.sh" all 2023 2024 \
      || die "MTA download failed. Rerun to retry; verified months are skipped."
  fi
fi

# 2. Raw files into HDFS
if [ -d data ] && ls data/mta_*.csv >/dev/null 2>&1; then
  in_hdfs=$(hdfs_count_files "$MTA_RAW" '^mta_[0-9]{4}-[0-9]{2}\.csv$')
  if [ "$in_hdfs" -lt 24 ]; then
    log "Loading raw MTA files into HDFS: $MTA_RAW"
    hdfs dfs -mkdir -p "$MTA_RAW"
    hdfs dfs -put -f data/mta_*.csv "$MTA_RAW"/ || die "hdfs put failed"
  fi
fi

# 3. The owner's MapReduce pipeline (scripts/pipeline.sh without the ingest step)
if [ "$RUN_PROFILE" = "1" ] && [ ! -f out/ridership/summary/_SUCCESS ] && ls data/mta_*.csv >/dev/null 2>&1; then
  log "Profiling raw ridership (scripts/profile.sh)"
  scripts/profile.sh data ridership 20 2>&1 | tee "$LOG_DIR/mta_profile.log" || die "MTA profiling failed"
fi
if ! step_done data_projected && ! step_done data_hourly; then
  if ! ls data/mta_*.csv >/dev/null 2>&1; then
    log "Local raw files were removed; copying them back from $MTA_RAW"
    hdfs dfs -get -f "$MTA_RAW"/mta_*.csv data/ || die "raw MTA files not found locally or in HDFS"
  fi
  log "Projecting to 8 columns (scripts/project.sh)"
  scripts/project.sh data data_projected 2>&1 | tee "$LOG_DIR/mta_project.log" || die "project step failed"
fi
if ! step_done data_hourly; then
  log "Aggregating to one row per station per hour (scripts/aggregate.sh)"
  scripts/aggregate.sh data_projected data_hourly 2>&1 | tee "$LOG_DIR/mta_aggregate.log" || die "aggregate step failed"
fi
if [ "$CLEAN_LOCAL" = "1" ]; then
  rm -rf data_projected
  hdfs_count_files "$MTA_RAW" '^mta_[0-9]{4}-[0-9]{2}\.csv$' | grep -qx 24 && rm -f data/mta_*.csv
fi
log "Cleaning (scripts/clean.sh)"
scripts/clean.sh data_hourly data_clean 2>&1 | tee "$LOG_DIR/mta_clean.log" || die "clean step failed"
log "Validating (scripts/validate.sh)"
scripts/validate.sh data_clean data_valid 2>&1 | tee "$LOG_DIR/mta_validate.log" || die "validate step failed"
log "Checking duplicates and missing hours (scripts/quality.sh)"
scripts/quality.sh data_valid data_quality 2>&1 | tee "$LOG_DIR/mta_quality.log" || die "quality step failed"
cp data_quality/report.txt "$LOG_DIR/mta_quality_report.txt" 2>/dev/null

# 4. Cleaned station x hour table into HDFS
ls data_valid/part-* >/dev/null 2>&1 || die "No part files in mta-data/data_valid"
log "Loading the cleaned table into HDFS: $MTA_CLEAN"
hdfs dfs -rm -r -f -skipTrash "$MTA_CLEAN" >/dev/null 2>&1
hdfs dfs -mkdir -p "$MTA_CLEAN"
hdfs dfs -put data_valid/part-* "$MTA_CLEAN"/ || die "hdfs put failed"
hdfs dfs -touchz "$MTA_CLEAN/_SUCCESS"
hdfs dfs -du -s -h "$MTA_CLEAN"
log "MTA done: $MTA_CLEAN"
