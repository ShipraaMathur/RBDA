#!/usr/bin/env bash
# NOAA hourly weather: download, load into HDFS, profile and clean with the
# existing scripts in weather-data/scripts/ (01 to 07).
#
#   raw CSVs -> weather-data/data/raw/        (scripts 01-04; 527 files, 2.9 GB)
#   HDFS raw -> /user/<login>/nyc-weather-profiling/raw      (script 05)
#   profile  -> /user/<login>/nyc-weather-profiling/profile  (script 06)
#   clean    -> /user/<login>/nyc-weather-profiling/clean    (script 07)
#
# By default the committed download manifest (data/weather-files.tsv) is
# reused, so the same files as the original run are fetched. Set
# REFRESH_MANIFEST=1 to rebuild the station list and manifest (scripts 01-03),
# for example when script 04 reports a size mismatch.
#
# Usage: bash analysis/pipelines/20_weather.sh
set -o pipefail
. "$(dirname "$0")/common.sh"
cd "$RBDA_REPO/weather-data" || die "weather-data/ not found"

# The weather scripts write to these paths relative to the HDFS home.
hdfs_raw="$HDFS_HOME/nyc-weather-profiling/raw"
hdfs_profile="$HDFS_HOME/nyc-weather-profiling/profile"
hdfs_clean="$HDFS_HOME/nyc-weather-profiling/clean"

if hdfs_done "$WEATHER_CLEAN" && [ "$FORCE" != "1" ]; then
  log "Weather station x hour table already exists: $WEATHER_CLEAN (set FORCE=1 to rebuild)"
  exit 0
fi

# 1. Station list and manifest
if [ "${REFRESH_MANIFEST:-0}" = "1" ] || [ ! -s data/weather-files.tsv ]; then
  log "Rebuilding the station list and download manifest (scripts 01-03)"
  bash scripts/01_download_station_inventory.sh || die "script 01 failed"
  python3 scripts/02_select_nearby_stations.py   || die "script 02 failed"
  python3 scripts/03_make_download_manifest.py   || die "script 03 failed"
fi
expected=$(awk 'NF' data/weather-files.tsv | wc -l)

# 2. Raw CSVs in HDFS
in_hdfs=$(hdfs_count_files "$hdfs_raw" '\.csv$')
if [ "$in_hdfs" -lt "$expected" ]; then
  log "Weather raw data in HDFS: $in_hdfs of $expected files. Downloading (script 04)."
  bash scripts/04_download_weather_data.sh || die "script 04 failed. Rerun it; finished files are skipped. If sizes differ, rerun with REFRESH_MANIFEST=1."
  log "Loading into HDFS (script 05)"
  bash scripts/05_ingest_hdfs.sh || die "script 05 failed"
else
  log "Weather raw data already in HDFS ($in_hdfs files)"
fi

if [ "${DOWNLOAD_ONLY:-0}" = "1" ]; then
  log "Weather raw data is ready (DOWNLOAD_ONLY=1, so no MapReduce jobs were run)"
  exit 0
fi

# 3. Profile (script 06 refuses to overwrite, so an old result is removed first)
if [ "$RUN_PROFILE" = "1" ]; then
  if hdfs_done "$hdfs_profile" && [ "$FORCE" != "1" ]; then
    log "Weather profile already exists: $hdfs_profile"
  else
    # Script 06 copies a 5-row snippet from the first manifest file; fetch
    # that one file back from HDFS if the local raw copies were removed.
    first_key=$(awk 'NF { print $1; exit }' data/weather-files.tsv)
    first_file="data/raw/${first_key/\//-}"
    if [ ! -f "$first_file" ]; then
      mkdir -p data/raw
      hdfs dfs -get "$hdfs_raw/$(basename "$first_file")" "$first_file" || die "could not fetch $first_file from HDFS"
    fi
    hdfs dfs -rm -r -f -skipTrash "$hdfs_profile" >/dev/null 2>&1
    log "Profiling weather data (script 06)"
    bash scripts/06_run_profiling.sh || die "script 06 failed"
  fi
fi

# 4. Clean (script 07)
hdfs dfs -rm -r -f -skipTrash "$hdfs_clean" >/dev/null 2>&1
log "Cleaning weather data (script 07)"
bash scripts/07_run_cleaning.sh || die "script 07 failed"
hdfs_done "$hdfs_clean" || die "Expected output not found: $hdfs_clean"
cp logs/clean.log "$LOG_DIR/weather_clean.log" 2>/dev/null
cp logs/profile.log "$LOG_DIR/weather_profile.log" 2>/dev/null

if [ "$CLEAN_LOCAL" = "1" ]; then
  log "Removing local raw weather files (they are in HDFS at $hdfs_raw)"
  rm -rf data/raw
fi
if [ "$WEATHER_CLEAN" != "$hdfs_clean" ]; then
  warn "WEATHER_CLEAN is set to $WEATHER_CLEAN, but this run wrote $hdfs_clean"
fi
log "Weather done: $hdfs_clean"
