#!/usr/bin/env bash
# Citi Bike: download, load into HDFS, profile and clean with the existing
# scripts in citibike-analytics/. Every stage that already finished is skipped,
# so with the data already processed this script only checks and exits.
#
#   raw zips  -> ~/citibike_zips           (ingest/fetch_zips.sh)
#   raw CSVs  -> /user/<login>/citibike/raw (ingest/ingest_local_zips.sh)
#   profile   -> citibike-analytics/profile_results.tsv
#   clean     -> /user/<login>/citibike/clean/{trips,borough_hour}
#
# Usage: bash analysis/pipelines/10_citibike.sh
set -o pipefail
. "$(dirname "$0")/common.sh"
cd "$RBDA_REPO/citibike-analytics" || die "citibike-analytics/ not found"
# shellcheck source=/dev/null
. ./env.sh

if hdfs_done "$CB_CLEAN_HOURLY" && [ "$FORCE" != "1" ]; then
  log "Citi Bike borough x hour table already exists: $CB_CLEAN_HOURLY (set FORCE=1 to rebuild)"
  exit 0
fi

# 1. Raw CSVs in HDFS (90 files expected)
raw_files=$(hdfs dfs -ls -R "$CB_RAW" 2>/dev/null | grep -c '\.csv$' || true)
if [ "${raw_files:-0}" -lt 90 ]; then
  log "Citi Bike raw data in HDFS: $raw_files of 90 CSV files. Loading."
  shopt -s nullglob
  zips=("$ZIP_DIR"/*.zip)
  if [ ${#zips[@]} -lt 13 ]; then
    log "Downloading the 13 Citi Bike archives into $ZIP_DIR"
    bash ingest/fetch_zips.sh || die "Citi Bike download failed. Upload the zips to $ZIP_DIR (see citibike-analytics/README.md, step 3) and rerun."
  fi
  if [ "$CLEAN_LOCAL" = "1" ]; then
    DELETE_ZIPS=1 bash ingest/ingest_local_zips.sh || die "Citi Bike ingest failed"
  else
    bash ingest/ingest_local_zips.sh || die "Citi Bike ingest failed"
  fi
else
  log "Citi Bike raw data already in HDFS ($raw_files CSV files)"
fi

if [ "${DOWNLOAD_ONLY:-0}" = "1" ]; then
  log "Citi Bike raw data is ready (DOWNLOAD_ONLY=1, so no MapReduce jobs were run)"
  exit 0
fi

# 2. Profile
if [ "$RUN_PROFILE" = "1" ]; then
  log "Profiling Citi Bike trips"
  bash profile/run_profile.sh 2>&1 | tee "$LOG_DIR/citibike_profile.log" || die "Citi Bike profiling failed"
fi

# 3. Clean (stage 1 trips, stage 2 borough x hour)
log "Cleaning Citi Bike trips"
bash clean/run_clean.sh 2>&1 | tee "$LOG_DIR/citibike_clean.log" || die "Citi Bike cleaning failed"
hdfs_done "$CB_CLEAN_HOURLY" || die "Expected output not found: $CB_CLEAN_HOURLY"
log "Citi Bike done: $CB_CLEAN_HOURLY"
