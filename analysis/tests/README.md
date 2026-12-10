# Known-answer test of the HiveQL and analysis queries

This test checks that the Hive tables and analysis queries in `analysis/hive/` and `analysis/queries/` measure weather effects correctly. It runs them on synthetic data where the right answer is known in advance and compares the results with that answer.

## Run it

```bash
pip install pyspark==4.0.1
bash analysis/tests/run_tests.sh
```

It needs Python 3.9 or later and Java 17 or 21, and takes about a minute. On Dataproc, where the default Java is 11, use the JDK that the MTA step downloads:

```bash
JAVA_HOME=analysis/tools/jdk-17 bash analysis/tests/run_tests.sh
```

Everything the test writes goes to `analysis/tests/work/`, which git ignores.

## What it does

1. **`make_synthetic_data.py`** writes two years (2023-2024) of data in the exact file formats of the four cleaned datasets: the Citi Bike borough x hour TSV, the weather station x UTC hour TSV with `\N` for missing values, the gzipped 20-column NYPD CSV, and the MTA CSV with quoted station names and a header in every part file. Weather is random but realistic (seasons, daily cycles, rain and snow events, heat and cold spells, missing readings), and the counts follow daily, weekly and seasonal patterns with random noise. On top of that, these effects are planted:

   | | Rainy | Snowy | Very hot | Very cold |
   | --- | --- | --- | --- | --- |
   | Citi Bike trips | -40% | -70% | -15% | -30% |
   | Subway entries | -5% | -20% | 0% | -5% |
   | 911 calls | -10% | -20% | +20% | -10% |

   It also works out, with its own Python code, which weather category every borough-hour should get. That code is written independently of the SQL. The random seed is fixed, so every run produces the same data.

2. **`run_sql_on_spark.py`** runs the five HiveQL steps and all analysis queries, unchanged, in a local Spark session with Hive support. It fills in the `${hivevar:...}` values the same way `run_hive.sh` does on Dataproc.

3. **`check_results.py`** compares the results with the planted answer and prints PASS or FAIL for each check:
   - the joined table has one row per borough per hour (87,710)
   - every borough-hour gets the same weather category as the independent rules
   - no trips, entries or calls are lost or double-counted
   - Citi Bike is empty for Staten Island
   - every measured effect is within 3 percentage points of the planted one (an exact match is not expected, because the data has random noise)

## Expected output

```
Structure
  PASS  borough-hours in the joined table: 87,710 (expected 87,710)
  PASS  weather category differs from the independent rules in 0 borough-hours
Totals
  PASS  Citi Bike trips: 1,362,798 in the joined table, 1,362,798 generated
  PASS  subway entries: 84,429,964 in the joined table, 84,429,964 generated
  PASS  911 calls: 393,990 in the joined table, 393,990 generated
  PASS  Staten Island rows with a Citi Bike value: 0 (expected 0)
Planted effects (tolerance 3 percentage points)
  PASS  citibike  rainy      planted  -40.0%  measured  -39.8%
  PASS  citibike  snowy      planted  -70.0%  measured  -71.0%
  PASS  citibike  very_hot   planted  -15.0%  measured  -15.1%
  PASS  citibike  very_cold  planted  -30.0%  measured  -31.0%
  PASS  subway    rainy      planted   -5.0%  measured   -4.3%
  PASS  subway    snowy      planted  -20.0%  measured  -21.2%
  PASS  subway    very_hot   planted   +0.0%  measured   -0.6%
  PASS  subway    very_cold  planted   -5.0%  measured   -5.5%
  PASS  calls     rainy      planted  -10.0%  measured  -10.5%
  PASS  calls     snowy      planted  -20.0%  measured  -20.4%
  PASS  calls     very_hot   planted  +20.0%  measured  +21.0%
  PASS  calls     very_cold  planted  -10.0%  measured   -8.5%

All checks passed
```

## What it does not cover

- **The MapReduce cleaning jobs.** These are checked by the full run on Dataproc instead: its logs in `analysis/logs/` show that each job reproduced its owner's documented counts exactly.
- **The Hive and Trino services themselves.** Spark SQL runs the same SQL files here. On the full data, Hive and Trino were both run and return the same results.
