#!/usr/bin/env python3
"""Run the project's HiveQL (analysis/hive/*.sql) and analysis queries
(analysis/queries/*.sql) on the synthetic data, using a local Spark session
with Hive support in place of the Hive and Trino services on Dataproc.

The SQL files are used unchanged: the ${hivevar:...} variables are filled in
here, the same way run_hive.sh passes them to Hive. Results are written to
work/results/<query>.tsv for check_results.py.

Usage: python3 analysis/tests/run_sql_on_spark.py   (needs: pip install pyspark, Java 17+)
"""
import csv
import glob
import os
import re
import shutil
import sys

os.environ.setdefault("PYSPARK_PYTHON", sys.executable)
from pyspark.sql import SparkSession  # noqa: E402

TESTS = os.path.dirname(os.path.abspath(__file__))
ANALYSIS = os.path.dirname(TESTS)
WORK = os.path.join(TESTS, "work")
DATA = os.path.join(WORK, "data")
WAREHOUSE = os.path.join(WORK, "warehouse")
RESULTS = os.path.join(WORK, "results")

if not os.path.isdir(DATA):
    sys.exit("No synthetic data found. Run make_synthetic_data.py first.")

for path in (WAREHOUSE, RESULTS, os.path.join(WORK, "metastore_db"), os.path.join(WORK, "spark-warehouse")):
    shutil.rmtree(path, ignore_errors=True)

# Reference tables, without their header line, as run_hive.sh uploads them
for name in ("borough", "weather_station", "holiday"):
    os.makedirs(os.path.join(WAREHOUSE, "reference", name))
    with open(os.path.join(ANALYSIS, "reference", f"{name}.tsv")) as src, \
            open(os.path.join(WAREHOUSE, "reference", name, f"{name}.tsv"), "w") as dst:
        dst.writelines(src.readlines()[1:])

os.chdir(WORK)  # keeps Spark's metastore_db and derby.log inside work/
spark = (SparkSession.builder.master("local[2]").appName("rbda-sql-test")
         .config("spark.sql.warehouse.dir", os.path.join(WORK, "spark-warehouse"))
         .config("spark.sql.shuffle.partitions", "4")
         .config("spark.driver.memory", "3g")
         .config("spark.ui.showConsoleProgress", "false")
         .enableHiveSupport().getOrCreate())
spark.sparkContext.setLogLevel("ERROR")

VARIABLES = {
    "db": "rbda_test", "warehouse": WAREHOUSE,
    "citibike_hourly": os.path.join(DATA, "citibike"),
    "weather_clean": os.path.join(DATA, "weather"),
    "nypd_clean": os.path.join(DATA, "nypd"),
    "mta_clean": os.path.join(DATA, "mta"),
    "hot_c": "30", "cold_c": "-5", "rain_mm": "0.25",
    "has_citibike": "1", "has_nypd": "1", "has_mta": "1",
}


def statements(text):
    """Split a SQL file into statements: drop -- comments, fill in variables."""
    lines = []
    for line in text.split("\n"):
        in_quote = False
        for j, ch in enumerate(line):
            if ch == "'":
                in_quote = not in_quote
            elif not in_quote and line[j:j + 2] == "--":
                line = line[:j]
                break
        lines.append(line)
    text = re.sub(r"\$\{hivevar:(\w+)\}", lambda m: VARIABLES[m.group(1)], "\n".join(lines))
    return [s.strip() for s in text.split(";") if s.strip()]


def run_file(path):
    result = None
    for statement in statements(open(path).read()):
        if statement.upper().startswith("SET "):
            continue  # Hive session settings, not needed in Spark
        result = spark.sql(statement)
    return result


for path in sorted(glob.glob(os.path.join(ANALYSIS, "hive", "[0-9]*.sql"))):
    print("hive step", os.path.basename(path))
    run_file(path)

spark.sql("USE rbda_test")
os.makedirs(RESULTS)
for path in sorted(glob.glob(os.path.join(ANALYSIS, "queries", "q*.sql"))):
    frame = run_file(path)
    rows = frame.collect()
    name = os.path.basename(path)[:-4]
    with open(os.path.join(RESULTS, f"{name}.tsv"), "w", newline="") as handle:
        writer = csv.writer(handle, delimiter="\t", lineterminator="\n")
        writer.writerow(frame.columns)
        writer.writerows([["" if v is None else v for v in row] for row in rows])
    print(f"query {name}: {len(rows)} rows")
spark.stop()
