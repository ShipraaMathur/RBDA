#!/usr/bin/env bash
# Input is data/weather-files.tsv and its downloaded CSVs under data/raw/.
# Output is the unchanged CSVs in HDFS at nyc-weather-profiling/raw/.
set -euo pipefail

# Work from the project directory. The HDFS path is relative to your HDFS home.
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
manifest=data/weather-files.tsv
hdfs_dir=nyc-weather-profiling/raw
if [[ ! -s "$manifest" ]]; then
  echo "Missing or empty manifest: $manifest" >&2
  exit 1
fi

# Check every manifest-listed local file before starting the HDFS copy.
files=()
expected_bytes=0
while IFS=$'\t' read -r key expected; do
  expected=${expected%$'\r'}
  if [[ ! "$key" =~ ^[0-9]{4}/[0-9]{11}\.csv$ || ! "$expected" =~ ^[1-9][0-9]*$ ]]; then
    echo "Invalid manifest entry: $key $expected" >&2
    exit 1
  fi
  file="data/raw/${key/\//-}"
  if [[ ! -f "$file" || $(stat -c %s "$file") != "$expected" ]]; then
    echo "Missing file or incorrect byte size: $file" >&2
    exit 1
  fi
  files+=("$file")
  expected_bytes=$((expected_bytes + expected))
done < "$manifest"
if [[ ${#files[@]} -eq 0 ]]; then
  echo "No files listed in the manifest." >&2
  exit 1
fi
printf 'Copying %d CSVs (%d bytes) into HDFS at %s/\n' \
  "${#files[@]}" "$expected_bytes" "$hdfs_dir"

# Create the HDFS directory and upload the selected files.
# -f allows this copy to be rerun by replacing files with the same names.
hadoop fs -mkdir -p "$hdfs_dir"
hadoop fs -put -f "${files[@]}" "$hdfs_dir/"

# HDFS -count reports directory count, file count, byte total, and path.
counts=$(hadoop fs -count "$hdfs_dir")
printf '\nDIR_COUNT FILE_COUNT CONTENT_SIZE PATH\n%s\n' "$counts"
read -r directories actual_files actual_bytes counted_path <<< "$counts"
if [[ "$actual_files" != "${#files[@]}" || "$actual_bytes" != "$expected_bytes" ]]; then
  echo "HDFS file count or byte total differs from the manifest." >&2
  exit 1
fi
printf '\nVerified HDFS ingestion: %s CSVs | %s bytes\nHDFS directory: %s/\n' \
  "$actual_files" "$actual_bytes" "$hdfs_dir"

