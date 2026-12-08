#!/usr/bin/env bash
# Download the raw data for every dataset and load it into HDFS, without
# running any MapReduce jobs. The datasets download in parallel, each with its
# own log in analysis/logs/download_<dataset>.log.
#
#   citibike  13 zip archives (10.3 GB)  -> /user/<login>/citibike/raw
#   weather   527 NOAA CSVs (2.9 GB)     -> /user/<login>/nyc-weather-profiling/raw
#   nypd      24 monthly CSVs (4.9 GB)   -> /user/<login>/nypd_cfs_raw
#   mta       24 monthly CSVs (7.5 GB)   -> /user/<login>/mta/raw, plus a local
#             copy in mta-data/data/ (the MTA jobs run in local mode)
#
# A dataset that is already in HDFS is skipped, and an interrupted download
# continues where it stopped when the script is run again. Afterwards,
# analysis/run_all.sh runs the MapReduce jobs without downloading again.
#
# Usage:
#   bash analysis/download_data.sh                  # all four datasets
#   bash analysis/download_data.sh weather nypd     # only some
#   nohup bash analysis/download_data.sh > analysis/logs/download.log 2>&1 &
set -o pipefail
. "$(dirname "$0")/pipelines/common.sh"

all=(citibike weather nypd mta)
datasets=("$@")
[ ${#datasets[@]} -eq 0 ] && datasets=("${all[@]}")

script_for() {
  case "$1" in
    citibike) echo 10_citibike.sh ;;
    weather)  echo 20_weather.sh ;;
    nypd)     echo 30_nypd_911.sh ;;
    mta)      echo 40_mta.sh ;;
    *) return 1 ;;
  esac
}

declare -A pids
for ds in "${datasets[@]}"; do
  s=$(script_for "$ds") || die "Unknown dataset '$ds'. Choose from: ${all[*]}"
  log "Starting $ds (log: analysis/logs/download_$ds.log)"
  DOWNLOAD_ONLY=1 RUN_PROFILE=0 bash "$ANALYSIS_DIR/pipelines/$s" > "$LOG_DIR/download_$ds.log" 2>&1 &
  pids[$ds]=$!
done

log "Downloading: ${datasets[*]}. Follow progress with: tail -f analysis/logs/download_<dataset>.log"
failed=()
for ds in "${datasets[@]}"; do
  if wait "${pids[$ds]}"; then
    log "$ds: $(tail -n 1 "$LOG_DIR/download_$ds.log" | sed 's/^\[[0-9:]*\] //')"
  else
    warn "$ds failed. Last lines of analysis/logs/download_$ds.log:"
    tail -n 5 "$LOG_DIR/download_$ds.log" | sed 's/^/    /' >&2
    failed+=("$ds")
  fi
done

echo
echo "== Raw data in HDFS"
for p in "$HDFS_HOME/citibike/raw" "$WEATHER_RAW" "$NYPD_RAW" "$MTA_RAW"; do
  hdfs dfs -du -s -h "$p" 2>/dev/null | sed 's/^/   /' || echo "   (none)  $p"
done

if [ ${#failed[@]} -gt 0 ]; then
  echo
  echo "Failed: ${failed[*]}. Rerun to continue: bash analysis/download_data.sh ${failed[*]}"
  exit 1
fi
echo
echo "All downloads finished. Next: nohup bash analysis/run_all.sh > analysis/logs/run_all.log 2>&1 &"
