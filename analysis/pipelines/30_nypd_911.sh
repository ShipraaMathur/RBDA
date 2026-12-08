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
# Raw data sources, in order of preference:
#   NYPD_INGEST_URI set     copy from that gs:// folder with distcp
#   NYPD_SOURCE=opendata    NYC Open Data API (owner's download script); when
#                           the API does not answer, github is used instead
#   NYPD_SOURCE=github      the owner's 24 gzipped monthly CSVs in Git LFS,
#                           checked against the row counts in his download log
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

# Download the owner's gzipped monthly CSVs from Git LFS, check each month's
# row count against his download log, and load the uncompressed CSV into HDFS.
fetch_nypd_from_github() {
  local dl="$WORK_DIR/nypd_download" y m name expected rows
  mkdir -p "$dl"
  log "Downloading the 24 monthly NYPD files from $NYPD_GITHUB_LFS (about 850 MB compressed)"
  curl -fsSL --retry 3 -o "$dl/download_log.txt" "$NYPD_GITHUB_RAW/download_log.txt" \
    || die "could not download $NYPD_GITHUB_RAW/download_log.txt"
  for y in 2023 2024; do
    for m in 01 02 03 04 05 06 07 08 09 10 11 12; do
      name="cfs_${y}_${m}"
      if hdfs dfs -test -e "$NYPD_RAW/$name.csv"; then
        echo "  $name: already in HDFS"; continue
      fi
      expected=$(awk -v k="$y-$m" '$1 == k { sub("expected=", "", $2); v = $2 } END { print v }' "$dl/download_log.txt")
      [ -n "$expected" ] || die "no expected row count for $y-$m in the download log"
      curl -fL --retry 3 --retry-delay 5 -sS -o "$dl/$name.csv.gz" "$NYPD_GITHUB_LFS/$name.csv.gz" \
        || die "download failed: $name.csv.gz (rerun to continue)"
      gzip -t "$dl/$name.csv.gz" || die "$name.csv.gz is not a valid gzip file (rerun to download it again)"
      gunzip -c "$dl/$name.csv.gz" > "$dl/$name.csv"
      rows=$(( $(wc -l < "$dl/$name.csv") - 1 ))
      if [ "$rows" -lt "$expected" ]; then
        die "$name has $rows rows, expected $expected"
      fi
      hdfs dfs -put -f "$dl/$name.csv" "$NYPD_RAW/$name.csv" || die "hdfs put failed for $name.csv"
      echo "  $name: $rows rows (expected $expected), loaded"
      rm -f "$dl/$name.csv" "$dl/$name.csv.gz"
    done
  done
}

# 1. Raw CSVs in HDFS (24 monthly files)
in_hdfs=$(hdfs_count_files "$NYPD_RAW" '^cfs_[0-9]{4}_[0-9]{2}\.csv$')
if [ "$in_hdfs" -lt 24 ]; then
  log "NYPD raw data in HDFS: $in_hdfs of 24 files"
  hdfs dfs -mkdir -p "$NYPD_RAW"
  if [ -n "$NYPD_INGEST_URI" ]; then
    log "Copying from $NYPD_INGEST_URI with distcp"
    hadoop distcp -update "$NYPD_INGEST_URI" "$NYPD_RAW" || die "distcp failed"
  else
    source_used="$NYPD_SOURCE"
    if [ "$source_used" = "opendata" ]; then
      code=$(curl -sS -m 30 -o /dev/null -w '%{http_code}' \
        "https://data.cityofnewyork.us/resource/d6zx-ckhd.csv?\$select=count(*)&\$where=incident_date%3E='2023-01-01T00:00:00'%20AND%20incident_date%3C'2023-01-02T00:00:00'" 2>/dev/null)
      if [ "$code" != "200" ]; then
        warn "NYC Open Data answered HTTP ${code:-none}; using the owner's copies on GitHub instead"
        source_used="github"
      fi
    fi
    if [ "$source_used" = "github" ]; then
      fetch_nypd_from_github
    else
      log "Downloading 2023-2024 month by month from NYC Open Data (about 4.9 GB)"
      (cd "$src" && bash ingestion/download_nypd_cfs.sh) || die "NYPD download failed. Rerun to retry, or set NYPD_SOURCE=github."
      log "Loading into HDFS: $NYPD_RAW"
      hdfs dfs -put -f "$src"/data/raw/cfs_*.csv "$NYPD_RAW"/ || die "hdfs put failed"
    fi
  fi
  in_hdfs=$(hdfs_count_files "$NYPD_RAW" '^cfs_[0-9]{4}_[0-9]{2}\.csv$')
  [ "$in_hdfs" -eq 24 ] || die "Expected 24 monthly CSVs in $NYPD_RAW, found $in_hdfs"
  hdfs dfs -du -s -h "$NYPD_RAW"
else
  log "NYPD raw data already in HDFS (24 files)"
fi

if [ "${DOWNLOAD_ONLY:-0}" = "1" ]; then
  log "NYPD raw data is ready (DOWNLOAD_ONLY=1, so no MapReduce jobs were run)"
  exit 0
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
