#!/usr/bin/env python3
# Input is data/nearby-stations.tsv from script 02 (all candidate station IDs).
# Output is data/weather-files.tsv: annual-file key and byte size, without a header.
# This script checks HTTP headers; the weather CSVs are downloaded in the next step.
import csv
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path
import re
import time
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen

BASE_URL = "https://noaa-global-hourly-pds.s3.amazonaws.com"
FIRST_YEAR = 2000
LAST_YEAR = 2024


def check_file(key):
    """Return the file size, or None when the annual file does not exist."""
    for attempt in range(3):
        try:
            request = Request(f"{BASE_URL}/{key}", method="HEAD")
            with urlopen(request, timeout=20) as response:
                size = int(response.headers["Content-Length"])
                if size <= 0:
                    raise ValueError(f"Non-positive file size for {key}")
                return size
        except HTTPError as error:
            if error.code == 404:
                error.close()
                return None
            retryable = error.code in (429, 500, 502, 503, 504)
            error.close()
            if not retryable or attempt == 2:
                raise
        except (URLError, OSError):
            if attempt == 2:
                raise
        time.sleep(attempt + 1)


def main():
    project_dir = Path(__file__).resolve().parent.parent
    source = project_dir / "data/nearby-stations.tsv"
    target = project_dir / "data/weather-files.tsv"

    # Read every candidate ID. Preserve leading zeros and check each distinct ID once.
    with source.open(newline="", encoding="utf-8") as input_file:
        reader = csv.DictReader(input_file, delimiter="\t")
        if not reader.fieldnames or "station_id" not in reader.fieldnames:
            raise SystemExit("Input TSV must have a station_id column.")
        station_ids = sorted({row["station_id"] for row in reader})
    if not station_ids or any(not re.fullmatch(r"[0-9]{11}", s) for s in station_ids):
        raise SystemExit("Input must contain valid 11-digit station IDs.")

    # Check every station-year combination, including years with no available file.
    keys = [f"{year}/{station}.csv" for station in station_ids
            for year in range(FIRST_YEAR, LAST_YEAR + 1)]
    print(f"Checking {len(station_ids)} station IDs for {FIRST_YEAR}-{LAST_YEAR}: "
          f"{len(keys)} possible annual files.", flush=True)
    files = []
    errors = []
    with ThreadPoolExecutor(max_workers=12) as pool:
        pending = {pool.submit(check_file, key): key for key in keys}
        for completed, future in enumerate(as_completed(pending), start=1):
            key = pending[future]
            try:
                size = future.result()
                if size is not None:
                    files.append((key, size))
            except Exception as error:
                errors.append((key, str(error)))
            if completed % 50 == 0 or completed == len(keys):
                print(f"Checked {completed}/{len(keys)} | found {len(files)} files "
                      f"| errors {len(errors)}", flush=True)

    # A 404 is expected for unavailable years. Other failures must not silently
    # produce an incomplete manifest or overwrite a previous successful result.
    if errors:
        for key, message in errors[:10]:
            print(f"Failed: {key}: {message}")
        raise SystemExit(f"{len(errors)} checks failed; manifest was not written. Rerun the script.")
    if not files:
        raise SystemExit("No annual files found; manifest was not written.")

    # Write completed results in reproducible year/station order.
    temporary = target.with_suffix(".tsv.part")
    with temporary.open("w", newline="", encoding="utf-8") as output_file:
        csv.writer(output_file, delimiter="\t", lineterminator="\n").writerows(sorted(files))
    temporary.replace(target)

    available_ids = {key.split("/")[1][:-4] for key, size in files}
    total_bytes = sum(size for key, size in files)
    print(f"\n{len(station_ids)} candidate station IDs; {len(available_ids)} with available files")
    print(f"{len(files)} CSVs | {total_bytes:,} bytes | {total_bytes / 1_000_000_000:.3f} GB")
    print(f"Saved to {target}")
    unavailable = sorted(set(station_ids) - available_ids)
    if unavailable:
        print("IDs with no available files in this period: " + ", ".join(unavailable))


if __name__ == "__main__":
    main()

