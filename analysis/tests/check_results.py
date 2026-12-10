#!/usr/bin/env python3
"""Compare the SQL results on the synthetic data with the planted truth.

Checks:
  1. The joined table has one row per borough per local hour (87,710).
  2. Every borough-hour gets the same weather category as an independent
     Python implementation of the rules (make_synthetic_data.py).
  3. No trips, entries or calls are lost or double-counted in the join.
  4. Citi Bike is empty for Staten Island.
  5. The measured percentage changes match the planted effects within
     TOLERANCE percentage points (the data has random noise, so an exact
     match is not expected).

Prints PASS or FAIL for every check and exits with status 1 on any failure.
Usage: python3 analysis/tests/check_results.py
"""
import csv
import json
import os
import sys

TOLERANCE = 3.0  # percentage points
WORK = os.path.join(os.path.dirname(os.path.abspath(__file__)), "work")
RESULTS = os.path.join(WORK, "results")

truth = json.load(open(os.path.join(WORK, "truth.json")))
failures = 0


def report(ok, text):
    global failures
    failures += 0 if ok else 1
    print(f"  {'PASS' if ok else 'FAIL'}  {text}")


def read(name):
    with open(os.path.join(RESULTS, name), newline="") as handle:
        return list(csv.DictReader(handle, delimiter="\t"))


rows = read("q99_tableau_borough_hour.tsv")

print("Structure")
report(len(rows) == 87710, f"borough-hours in the joined table: {len(rows):,} (expected 87,710)")

mismatches = sum(
    1 for r in rows
    if truth["cats"].get(f"{r['borough_code']}|{r['local_date']}|{int(float(r['local_hour']))}")
    != r["weather_category"])
report(mismatches == 0, f"weather category differs from the independent rules in {mismatches} borough-hours")

print("Totals")
for label, column, key in (("Citi Bike trips", "citibike_trips", "citibike"),
                           ("subway entries", "subway_ridership", "subway"),
                           ("911 calls", "calls_total", "calls")):
    total = sum(int(float(r[column])) for r in rows if r[column] != "")
    report(total == truth["totals"][key],
           f"{label}: {total:,} in the joined table, {truth['totals'][key]:,} generated")

si_bike = sum(1 for r in rows if r["borough_code"] == "SI" and r["citibike_trips"] != "")
report(si_bike == 0, f"Staten Island rows with a Citi Bike value: {si_bike} (expected 0)")

print(f"Planted effects (tolerance {TOLERANCE:g} percentage points)")
summary = {r["weather_category"]: r for r in read("q01_category_summary.tsv")}
for measure, column in (("citibike", "citibike_pct"), ("subway", "subway_pct"),
                        ("calls", "calls_total_pct")):
    for category in ("rainy", "snowy", "very_hot", "very_cold"):
        planted = round(100 * (truth["effects"][measure][category] - 1), 1)
        measured = float(summary[category][column])
        report(abs(measured - planted) <= TOLERANCE,
               f"{measure:9s} {category:10s} planted {planted:+6.1f}%  measured {measured:+6.1f}%")

print()
if failures:
    print(f"{failures} check(s) FAILED")
    sys.exit(1)
print("All checks passed")
