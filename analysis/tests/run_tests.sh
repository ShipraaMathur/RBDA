#!/usr/bin/env bash
# Check the Hive SQL and the analysis queries against a known answer:
#   1. make synthetic data with planted weather effects
#   2. run analysis/hive/*.sql and analysis/queries/*.sql on it with local Spark
#   3. compare the results with what was planted
# Takes about 3-5 minutes. Needs Python 3.9+, Java 17 or 21, and pyspark:
#   pip install pyspark==4.0.1
# On Dataproc (Java 11), use the JDK that 40_mta.sh downloads:
#   JAVA_HOME=analysis/tools/jdk-17 bash analysis/tests/run_tests.sh
#
# Usage: bash analysis/tests/run_tests.sh
set -euo pipefail
cd "$(dirname "$0")"
python3 -c "import pyspark" 2>/dev/null || { echo "pyspark is not installed: pip install pyspark==4.0.1" >&2; exit 1; }
echo "== 1. Synthetic data"
python3 make_synthetic_data.py
echo
echo "== 2. Hive SQL and queries on Spark"
python3 run_sql_on_spark.py 2>&1 | grep -E "^(hive step|query )"
echo
echo "== 3. Results against the planted answer"
python3 check_results.py
