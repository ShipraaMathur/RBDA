#!/usr/bin/env bash
# NYPD Calls for Service: download, load into HDFS, profile and clean with the
# existing code in nyc-911-data/.
#
#   raw CSVs -> nyc-911-data/data/raw/cfs_YYYY_MM.csv   (ingestion/download_nypd_cfs.sh)
#   HDFS raw -> $NYPD_RAW      (24 monthly CSVs, 4.8 GB)
#   profile  -> $NYPD_PROFILE  (profiling/ job)
#   clean    -> $NYPD_CLEAN    (cleaning/ job, 24 gzipped monthly CSVs)
#
# The original run scripts have the owner's HDFS paths written in them. They
# are copied into analysis/work/ with only those path lines changed to the
# paths in env.sh, and then run unchanged otherwise.
#
# If this node cannot reach data.cityofnewyork.us, download the CSVs on a
# laptop with ingestion/download_nypd_cfs.sh, upload them through
# https://dataproc.hpc.nyu.edu/ingest, and set NYPD_INGEST_URI to that gs:// folder.
#
# Optional: export SOCRATA_APP_TOKEN=<token> to avoid API throttling.
# Usage: bash analysis/pipelines/30_nypd_911.sh
set -o pipefail
. "$(dirname "$0")/common.sh"
src="$RBDA_REPO/nyc-911-data"
[ -d "$src" ] || die "nyc-911-data/ not found"

if hdfs_done "$NYPD_CLEAN" && [ "$FORCE" != "1" ]; then
  log "NYPD cleaned calls already exist: $NYPD_CLEAN (set FORCE=1 to rebuild)"
  exit 0
fi

# 1. Raw CSVs in HDFS (24 monthly files)
in_hdfs=$(hdfs_count_files "$NYPD_RAW" '^cfs_[0-9]{4}_[0-9]{2}\.csv$')
if [ "$in_hdfs" -lt 24 ]; then
  log "NYPD raw data in HDFS: $in_hdfs of 24 files"
  hdfs dfs -mkdir -p "$NYPD_RAW"
  if [ -n "$NYPD_INGEST_URI" ]; then
    log "Copying from $NYPD_INGEST_URI with distcp"
    hadoop distcp -update "$NYPD_INGEST_URI" "$NYPD_RAW" || die "distcp failed"
  else
    log "Downloading 2023-2024 month by month from NYC Open Data (about 4.9 GB)"
    (cd "$src" && bash ingestion/download_nypd_cfs.sh) || die "NYPD download failed. Rerun to retry the failed months."
    log "Loading into HDFS: $NYPD_RAW"
    hdfs dfs -put -f "$src"/data/raw/cfs_*.csv "$NYPD_RAW"/ || die "hdfs put failed"
  fi
  in_hdfs=$(hdfs_count_files "$NYPD_RAW" '^cfs_[0-9]{4}_[0-9]{2}\.csv$')
  [ "$in_hdfs" -eq 24 ] || die "Expected 24 monthly CSVs in $NYPD_RAW, found $in_hdfs"
  hdfs dfs -du -s -h "$NYPD_RAW"
else
  log "NYPD raw data already in HDFS (24 files)"
fi

# 2. Copy the job files and point the run scripts at the paths in env.sh
work="$WORK_DIR/nypd"
rm -rf "$work"; mkdir -p "$work/profiling" "$work/cleaning"
cp "$src"/profiling/profile_mapper.py "$src"/profiling/profile_reducer.py "$work/profiling/"
cp "$src"/cleaning/clean_mapper.py "$src"/cleaning/clean_reducer.py "$work/cleaning/"
sed -e "s#^INPUT=.*#INPUT=$NYPD_RAW#" -e "s#^OUTPUT=.*#OUTPUT=$NYPD_PROFILE#" \
  "$src/profiling/run_profile.sh" > "$work/profiling/run_profile.sh"
sed -e "s#^RAW=.*#RAW=$NYPD_RAW#" -e "s#^CLEAN=.*#CLEAN=$NYPD_CLEAN#" \
  "$src/cleaning/run_clean.sh" > "$work/cleaning/run_clean.sh"
grep -q "^INPUT=$NYPD_RAW\$" "$work/profiling/run_profile.sh" || die "could not set the profile input path"
grep -q "^CLEAN=$NYPD_CLEAN\$" "$work/cleaning/run_clean.sh"  || die "could not set the clean output path"

# 3. Profile
if [ "$RUN_PROFILE" = "1" ]; then
  log "Profiling NYPD calls"
  bash "$work/profiling/run_profile.sh" 2>&1 | tee "$LOG_DIR/nypd_profile.log" || die "NYPD profiling failed"
  cp "$work/profiling/profile_results.tsv" "$LOG_DIR/nypd_profile_results.tsv" 2>/dev/null
fi

# 4. Clean
log "Cleaning NYPD calls"
bash "$work/cleaning/run_clean.sh" 2>&1 | tee "$LOG_DIR/nypd_clean.log" || die "NYPD cleaning failed"
hdfs_done "$NYPD_CLEAN" || die "Expected output not found: $NYPD_CLEAN"
cp "$work/cleaning/clean_summary.txt" "$LOG_DIR/nypd_clean_summary.txt" 2>/dev/null

if [ "$CLEAN_LOCAL" = "1" ] && [ -d "$src/data/raw" ]; then
  log "Removing local raw NYPD files (they are in HDFS at $NYPD_RAW)"
  rm -rf "$src/data/raw"
fi
log "NYPD done: $NYPD_CLEAN"
