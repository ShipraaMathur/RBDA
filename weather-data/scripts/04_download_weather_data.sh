#!/usr/bin/env bash
# Input is data/weather-files.tsv from script 03: file key and expected byte size.
# Output is data/raw/YYYY-STATION.csv, containing the unchanged NOAA weather CSVs.
set -euo pipefail

# Work from the project directory, regardless of where this script is called.
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
manifest=data/weather-files.tsv
mkdir -p data/raw
if [[ ! -s "$manifest" ]]; then
  echo "Missing or empty manifest: $manifest" >&2
  exit 1
fi

# Count the expected files and bytes using only the small manifest.
read -r expected_files expected_bytes < <(
  awk 'NF {files++; bytes += $2} END {printf "%d %.0f\n", files, bytes}' "$manifest"
)
printf 'Downloading/checking %s CSVs (%s bytes), up to 8 at a time.\n' \
  "$expected_files" "$expected_bytes"

# Give each worker one file key and its expected size. Remove Windows line endings.
tr -d '\r' < "$manifest" |
  xargs -r -n 2 -P 8 bash -c '
    set -euo pipefail
    key=$1
    expected=$2
    if [[ ! "$key" =~ ^[0-9]{4}/[0-9]{11}\.csv$ || ! "$expected" =~ ^[1-9][0-9]*$ ]]; then
      echo "Invalid manifest entry: $key $expected" >&2
      exit 1
    fi

    # Example: 2023/72505394728.csv becomes data/raw/2023-72505394728.csv.
    target="data/raw/${key/\//-}"
    if [[ -f "$target" && $(stat -c %s "$target") == "$expected" ]]; then
      printf "Already verified: %s\n" "$key"
      exit 0
    fi

    # Download to a temporary file; retry transient failures up to three times.
    curl -fsSL --retry 3 --connect-timeout 15 --max-time 120 \
      "https://noaa-global-hourly-pds.s3.amazonaws.com/$key" \
      -o "$target.part"

    # Publish the file only after its byte size matches the manifest.
    actual=$(stat -c %s "$target.part")
    if [[ "$actual" != "$expected" ]]; then
      echo "Size mismatch for $key: expected $expected, got $actual" >&2
      exit 1
    fi
    mv -- "$target.part" "$target"
    printf "Downloaded and verified: %s\n" "$key"
  ' _

# Check that the directory totals match the manifest before proceeding to HDFS.
read -r actual_files actual_bytes < <(
  find data/raw -maxdepth 1 -type f -name '*.csv' -printf '%s\n' |
    awk '{bytes += $1} END {printf "%d %.0f\n", NR, bytes}'
)
if [[ "$actual_files" != "$expected_files" || "$actual_bytes" != "$expected_bytes" ]]; then
  echo "Directory totals differ from the manifest. Check data/raw before ingestion." >&2
  exit 1
fi
printf '\nVerified: %s CSVs | %s bytes\nSaved in: %s/data/raw\n' \
  "$actual_files" "$actual_bytes" "$PWD"

