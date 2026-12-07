#!/usr/bin/env bash
# Run the whole project on the Dataproc master node, in order:
#
#   check     pipelines/00_check_cluster.sh   pre-flight checks
#   citibike  pipelines/10_citibike.sh        Citi Bike download, ingest, profile, clean
#   weather   pipelines/20_weather.sh         NOAA weather download, ingest, profile, clean
#   nypd      pipelines/30_nypd_911.sh        NYPD 911 download, ingest, profile, clean
#   mta       pipelines/40_mta.sh             MTA subway download, ingest, MapReduce jobs
#   hive      run_hive.sh                     Hive analysis tables
#   queries   run_queries.sh                  Trino (or Hive) analysis queries -> results/
#
# Each dataset step skips work that is already finished, so the script can be
# rerun after a failure. The downloads and jobs take a few hours in total, so
# start it inside tmux or screen, or with nohup:
#   nohup bash analysis/run_all.sh > analysis/logs/run_all.log 2>&1 &
#
# Usage:
#   bash analysis/run_all.sh                  # every step
#   bash analysis/run_all.sh weather nypd     # only the named steps
set -o pipefail
. "$(dirname "$0")/pipelines/common.sh"

all_steps=(check citibike weather nypd mta hive queries)
steps=("$@")
[ ${#steps[@]} -eq 0 ] && steps=("${all_steps[@]}")

for s in "${steps[@]}"; do
  case "$s" in
    check)    bash "$ANALYSIS_DIR/pipelines/00_check_cluster.sh" || true ;;
    citibike) bash "$ANALYSIS_DIR/pipelines/10_citibike.sh" ;;
    weather)  bash "$ANALYSIS_DIR/pipelines/20_weather.sh" ;;
    nypd)     bash "$ANALYSIS_DIR/pipelines/30_nypd_911.sh" ;;
    mta)      bash "$ANALYSIS_DIR/pipelines/40_mta.sh" ;;
    hive)     bash "$ANALYSIS_DIR/run_hive.sh" ;;
    queries)  bash "$ANALYSIS_DIR/run_queries.sh" ;;
    *) die "Unknown step '$s'. Steps: ${all_steps[*]}" ;;
  esac || die "Step '$s' failed. Fix the problem and rerun: bash analysis/run_all.sh $s"
done
log "Finished: ${steps[*]}"
