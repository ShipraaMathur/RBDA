#!/usr/bin/env bash
# Build the Hive analysis tables from the cleaned datasets.
#
#   10_sources.sql         database, reference tables, tables over each cleaned output
#   20_calendar.sql        every borough x local hour of 2023-2024
#   30_borough_hour.sql    Citi Bike, NYPD and MTA counted per borough x hour
#   40_weather.sql         weather per borough x hour with the weather category
#   50_analysis_table.sql  joined table, normal-weather baselines, final table
#
# Usage:
#   bash analysis/run_hive.sh          # all steps
#   bash analysis/run_hive.sh 40       # start from step 40 (earlier tables already built)
#
# A dataset whose cleaned output is missing stops the run. Set ALLOW_MISSING=1
# to build the tables anyway; that dataset's columns are then NULL.
set -o pipefail
. "$(dirname "$0")/pipelines/common.sh"
first_step="${1:-00}"

# 1. Which cleaned datasets are available
flag() { if hdfs_done "$1" || [ "$(hdfs_count_files "$1" '.')" -gt 0 ]; then echo 1; else echo 0; fi; }
has_citibike=$(flag "$CITIBIKE_HOURLY")
has_weather=$(flag "$WEATHER_CLEAN")
has_nypd=$(flag "$NYPD_CLEAN")
has_mta=$(flag "$MTA_CLEAN")
log "Cleaned inputs found (1 = yes): citibike=$has_citibike weather=$has_weather nypd=$has_nypd mta=$has_mta"
[ "$has_weather" = 1 ] || die "Weather data not found at $WEATHER_CLEAN. Run analysis/pipelines/20_weather.sh or set WEATHER_CLEAN."
if [ "$has_citibike$has_nypd$has_mta" != "111" ] && [ "${ALLOW_MISSING:-0}" != "1" ]; then
  die "Some cleaned datasets are missing (see above). Run their pipeline, point env.sh at a teammate's copy, or set ALLOW_MISSING=1."
fi

# 2. Reference files into HDFS
log "Uploading reference tables to $RBDA_WAREHOUSE/reference"
for name in borough weather_station holiday; do
  hdfs dfs -mkdir -p "$RBDA_WAREHOUSE/reference/$name"
  # The header line documents the file in the repository. It is dropped here so
  # Hive, Trino and any other reader see only data rows.
  tail -n +2 "$ANALYSIS_DIR/reference/$name.tsv" \
    | hdfs dfs -put -f - "$RBDA_WAREHOUSE/reference/$name/$name.tsv" \
    || die "could not upload reference/$name.tsv"
done

# 3. The HiveQL steps
vars=(
  --hivevar "db=$HIVE_DB"
  --hivevar "warehouse=$RBDA_WAREHOUSE"
  --hivevar "citibike_hourly=$CITIBIKE_HOURLY"
  --hivevar "weather_clean=$WEATHER_CLEAN"
  --hivevar "nypd_clean=$NYPD_CLEAN"
  --hivevar "mta_clean=$MTA_CLEAN"
  --hivevar "hot_c=$HOT_C"
  --hivevar "cold_c=$COLD_C"
  --hivevar "rain_mm=$RAIN_MM"
  --hivevar "has_citibike=$has_citibike"
  --hivevar "has_nypd=$has_nypd"
  --hivevar "has_mta=$has_mta"
)
for sql in "$ANALYSIS_DIR"/hive/[0-9]*.sql; do
  step=$(basename "$sql" | cut -c1-2)
  [ "$step" \< "$first_step" ] && continue
  log "Hive step $(basename "$sql")"
  hive_file "$sql" "${vars[@]}" 2>&1 | tee "$LOG_DIR/hive_$(basename "$sql" .sql).log" \
    || die "Hive step failed: $(basename "$sql") (see $LOG_DIR/hive_$(basename "$sql" .sql).log)"
done
log "Hive tables ready in database $HIVE_DB. Next: bash analysis/run_queries.sh"
