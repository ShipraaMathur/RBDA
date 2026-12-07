#!/usr/bin/env bash
# Pre-flight checks on the Dataproc master node. Read the output before
# starting the long jobs. Nothing is changed.
#
# Usage: bash analysis/pipelines/00_check_cluster.sh
. "$(dirname "$0")/common.sh"

echo "== 1. Who and where"
echo "   login:          $(whoami)"
echo "   repository:     $RBDA_REPO"
echo "   HDFS home:      $HDFS_HOME"
echo "   Hive database:  $HIVE_DB (stored under $RBDA_WAREHOUSE)"

echo
echo "== 2. Local disk in the home folder"
echo "   Peak local use is about 13 GB, during the MTA jobs (raw CSVs plus the"
echo "   projected copy). Set CLEAN_LOCAL=1 to delete local raw files once they"
echo "   are in HDFS."
df -h "$HOME" | sed 's/^/   /'

echo
echo "== 3. HDFS space"
hdfs dfs -df -h / 2>&1 | sed 's/^/   /'
hdfs dfs -du -s -h "$HDFS_HOME" 2>&1 | sed 's/^/   used in home: /'

echo
echo "== 4. Tools"
printf '   %-10s %s\n' python3 "$(python3 --version 2>&1)"
printf '   %-10s %s\n' java "$(java -version 2>&1 | grep -m1 version)"
printf '   %-10s %s\n' javac "$(javac -version 2>&1 | grep -m1 javac)"
printf '   %-10s %s\n' hadoop "$(hadoop version 2>/dev/null | head -1)"
streaming=$(ls /usr/lib/hadoop/hadoop-streaming*.jar /usr/lib/hadoop-mapreduce/hadoop-streaming*.jar 2>/dev/null | head -1)
printf '   %-10s %s\n' streaming "${streaming:-NOT FOUND}"
for c in hive beeline "$TRINO_CMD" mvn; do
  printf '   %-10s %s\n' "$c" "$(command -v "$c" || echo 'not found')"
done
m=$(java_major "$(command -v java)")
if [ "${m:-0}" -lt 17 ]; then
  echo "   Note: the MTA jobs need Java 17; 40_mta.sh will download a JDK into analysis/tools/."
fi

echo
echo "== 5. Can this node reach the data sources? (2xx or 3xx is good)"
check() {
  printf '   %-34s ' "$1"
  curl -sS -m 20 -o /dev/null -r 0-0 -w 'HTTP %{http_code}\n' "$2" 2>&1 | tail -1
}
check "Citi Bike bucket"           "https://s3.amazonaws.com/tripdata/202401-citibike-tripdata.zip"
check "NOAA ISD bucket"            "https://noaa-global-hourly-pds.s3.amazonaws.com/2024/72505394728.csv"
check "NOAA station inventory"     "https://www.ncei.noaa.gov/pub/data/noaa/isd-history.csv"
check "NYC Open Data (NYPD)"       "https://data.cityofnewyork.us/resource/d6zx-ckhd.csv?\$limit=1"
check "data.ny.gov (MTA)"          "https://data.ny.gov/resource/wujg-7c2s.csv?\$limit=1"
check "Adoptium (JDK 17)"          "https://api.adoptium.net/v3/info/available_releases"
check "Maven Central"              "https://repo.maven.apache.org/maven2/"

echo
echo "== 6. What is already in HDFS"
status() {
  if hdfs_done "$2"; then s="done"
  elif hdfs_exists "$2"; then s="$(hdfs_count_files "$2" '.') files"
  else s="missing"; fi
  printf '   %-22s %-20s %s\n' "$1" "$s" "$2"
}
status "Citi Bike hourly"      "$CITIBIKE_HOURLY"
status "Weather raw"           "$WEATHER_RAW"
status "Weather clean"         "$WEATHER_CLEAN"
status "NYPD raw"              "$NYPD_RAW"
status "NYPD clean"            "$NYPD_CLEAN"
status "MTA raw"               "$MTA_RAW"
status "MTA clean"             "$MTA_CLEAN"

echo
echo "== 7. Trino"
if command -v "$TRINO_CMD" >/dev/null 2>&1; then
  printf '   '
  $TRINO_CMD --server "$TRINO_SERVER" --execute "SELECT 'Trino is reachable'" 2>&1 | tail -1
else
  echo "   $TRINO_CMD not found. The analysis queries can run in Hive instead: QUERY_ENGINE=hive"
fi
