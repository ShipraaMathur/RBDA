#!/usr/bin/env bash
# Input is NOAA's public ISD station-inventory URL.
# Output is data/isd-history.csv on the Dataproc VM.
set -euo pipefail

# Work from the project directory, one level above scripts/.
cd "$(dirname "$0")/.."
mkdir -p data

# Download to a temporary file. Retry transient failures up to three times.
curl -fsSL --retry 3 \
  https://www.ncei.noaa.gov/pub/data/noaa/isd-history.csv \
  -o data/isd-history.csv.part

# Give the completed download its final filename.
mv data/isd-history.csv.part data/isd-history.csv

# Display the header, two station records, and file size for verification.
head -n 3 data/isd-history.csv
ls -lh data/isd-history.csv
