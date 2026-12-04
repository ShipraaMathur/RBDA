#!/usr/bin/env bash
# Input is the NOAA CSV directory in HDFS at nyc-weather-profiling/raw/.
# Output is HDFS nyc-weather-profiling/profile/ and local results/profile.tsv.
# The local manifest/raw CSVs also supply a small dataset snippet for submission.
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."

input=nyc-weather-profiling/raw
output=${1:-nyc-weather-profiling/profile}
mkdir -p build/profile-classes logs results

# Hadoop requires a new output directory for each job run. Preserve earlier results.
if ! hadoop fs -test -d "$input"; then
  echo "HDFS input directory not found: $input" >&2
  exit 1
fi
if hadoop fs -test -e "$output"; then
  echo "HDFS output already exists: $output" >&2
  echo "To rerun, supply a new path: bash scripts/06_run_profiling.sh nyc-weather-profiling/profile-rerun" >&2
  exit 1
fi

# Compile the driver, mapper, and reducer stored under mapreduce/profiler/.
javac -classpath "$(hadoop classpath)" -d build/profile-classes \
  mapreduce/profiler/WeatherProfile.java \
  mapreduce/profiler/WeatherProfileMapper.java \
  mapreduce/profiler/WeatherProfileReducer.java
jar cf build/weather-profile.jar -C build/profile-classes .

# Submit the raw Java MapReduce job and retain its progress/counters in a log.
# pipefail makes a failed Hadoop job stop this script even when tee succeeds.
hadoop jar build/weather-profile.jar WeatherProfile "$input" "$output" \
  2>&1 | tee logs/profile.log

# Copy the small aggregated results from HDFS after successful job completion.
hadoop fs -cat "$output/part-r-*" > results/profile.tsv.part
mv -- results/profile.tsv.part results/profile.tsv

# Include the header and first five observations from the first manifest-listed CSV.
# Only this small snippet is copied; the complete raw dataset is not packaged.
IFS=$'\t' read -r sample_key sample_size < data/weather-files.tsv
head -n 6 "data/raw/${sample_key/\//-}" > results/raw-weather-sample.csv

printf '\nProfiling completed.\nHDFS results: %s/\n' "$output"
printf 'Local summary: results/profile.tsv\nJob log: logs/profile.log\nDataset snippet: results/raw-weather-sample.csv\n'
printf '\nSummary columns: station_id, year, metric, value\n'
head -n 12 results/profile.tsv
