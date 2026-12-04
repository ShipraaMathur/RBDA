#!/usr/bin/env python3
# Input is data/isd-history.csv, downloaded by script 01.
# Output is data/nearby-stations.tsv, listing stations near NYC.
import csv
from pathlib import Path

# Locate the project directory relative to this script.
project_dir = Path(__file__).resolve().parent.parent
source = project_dir / "data/isd-history.csv"
target = project_dir / "data/nearby-stations.tsv"
temporary = target.with_suffix(".tsv.part")
count = 0

with source.open(newline="", encoding="utf-8-sig") as input_file, \
        temporary.open("w", newline="", encoding="utf-8") as output_file:
    reader = csv.DictReader(input_file)
    writer = csv.writer(output_file, delimiter="\t", lineterminator="\n")
    writer.writerow(["station_id", "name", "latitude", "longitude", "begin", "end"])

    for station in reader:
        # Skip inventory records whose coordinates cannot be read.
        try:
            latitude = float(station["LAT"])
            longitude = float(station["LON"])
        except ValueError:
            continue

        # Select a geographic rectangle around NYC and nearby NY/NJ/CT areas.
        nearby = 40.3 <= latitude <= 41.3 and -74.8 <= longitude <= -72.8
        # Include station records whose dates overlap any part of 2000-2024.
        overlaps = station["BEGIN"] <= "20241231" and station["END"] >= "20000101"
        if nearby and overlaps:
            station_id = station["USAF"] + station["WBAN"]
            writer.writerow([station_id, station["STATION NAME"], latitude,
                             longitude, station["BEGIN"], station["END"]])
            count += 1

# Publish the completed file and display the selected records for inspection.
temporary.replace(target)
print(f"Selected {count} station records. Saved to {target}")
print(target.read_text(encoding="utf-8"), end="")
