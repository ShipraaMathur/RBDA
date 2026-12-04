#!/usr/bin/env bash
# Input is the original NOAA CSVs in HDFS at nyc-weather-profiling/raw/.
# Output is a 14-column station-hour TSV dataset in HDFS nyc-weather-profiling/clean/.
# Local outputs are logs/clean.log, a schema header, a five-row sample, and HDFS counts.
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."

input=nyc-weather-profiling/raw
output=${1:-nyc-weather-profiling/clean}
mkdir -p build/clean-classes logs results
if ! hadoop fs -test -d "$input"; then
  echo "HDFS input directory not found: $input" >&2
  exit 1
fi
if hadoop fs -test -e "$output"; then
  echo "HDFS output already exists: $output" >&2
  echo "Supply a new path to rerun: bash scripts/07_run_cleaning.sh nyc-weather-profiling/clean-rerun" >&2
  exit 1
fi

# Reuse the profiler mapper's CSV parsing helpers when compiling the cleaner.
javac -classpath "$(hadoop classpath)" -d build/clean-classes \
  mapreduce/profiler/WeatherProfileMapper.java \
  mapreduce/cleaner/WeatherClean.java \
  mapreduce/cleaner/WeatherCleanMapper.java \
  mapreduce/cleaner/WeatherCleanReducer.java
jar cf build/weather-clean.jar -C build/clean-classes .

# Four reducers produce four partitions of the same cleaned table. No combiner is used.
hadoop jar build/weather-clean.jar WeatherClean "$input" "$output" \
  2>&1 | tee logs/clean.log
hadoop fs -count "$output" | tee results/clean-hdfs-count.txt

# Data partitions have no headers; keep their column order in a separate schema file.
printf 'station_id\thour_utc\thour_nyc\tlocal_date\tlocal_hour\tiso_weekday\tlocal_month\ttemperature_c\ttemperature_observed_at_utc\tprecipitation_1h_mm\tprecipitation_observed_at_utc\tprecipitation_trace\tpresent_weather_codes\tsource_report_count\n' \
  > results/clean-schema.tsv

# Save five complete rows, with a header, for the report and inspection.
# sed consumes the first partition's stream so pipefail can detect HDFS read errors.
cat results/clean-schema.tsv > results/clean-sample.tsv.part
hadoop fs -cat "$output/part-r-00000" | sed -n '1,5p' >> results/clean-sample.tsv.part
mv -- results/clean-sample.tsv.part results/clean-sample.tsv

printf '\nCleaning completed.\nHDFS dataset: %s/\n' "$output"
printf 'Job log: logs/clean.log\nSchema: results/clean-schema.tsv\nSample: results/clean-sample.tsv\n'
head -n 6 results/clean-sample.tsv
