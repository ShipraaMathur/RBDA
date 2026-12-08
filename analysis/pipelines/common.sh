#!/usr/bin/env bash
# Helper functions shared by the scripts in analysis/. Sourced, not run.

# shellcheck source=../env.sh
. "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/env.sh"
mkdir -p "$LOG_DIR" "$RESULTS_DIR" "$WORK_DIR"

log()  { printf '\n[%s] %s\n' "$(date '+%H:%M:%S')" "$*"; }
warn() { printf '[%s] WARNING: %s\n' "$(date '+%H:%M:%S')" "$*" >&2; }
die()  { printf '[%s] ERROR: %s\n' "$(date '+%H:%M:%S')" "$*" >&2; exit 1; }

# True when an HDFS path exists
hdfs_exists() { hdfs dfs -test -e "$1" 2>/dev/null; }

# True when a MapReduce output folder finished (has _SUCCESS)
hdfs_done() { hdfs dfs -test -e "$1/_SUCCESS" 2>/dev/null; }

# Number of files directly under an HDFS folder whose name matches an
# extended regular expression, e.g. hdfs_count_files /path 'cfs_.*\.csv$'
hdfs_count_files() {
  hdfs dfs -ls "$1" 2>/dev/null | awk '$1 ~ /^-/ { print $NF }' | awk -F/ '{ print $NF }' \
    | grep -cE "$2" || true
}

# Major version of a java binary (8, 11, 17, ...)
java_major() {
  "$1" -version 2>&1 | awk -F'[".]' '/version/ { print ($2 == "1" ? $3 : $2); exit }'
}

# Make JDK 17 and Maven available for the MTA jobs. The cluster's default Java
# is 11, and the MTA code needs 17, so a JDK is downloaded into analysis/tools/
# when no suitable one is found. Nothing outside the repository is changed.
ensure_jdk17_and_maven() {
  local java_bin m arch url found=0
  mkdir -p "$TOOLS_DIR"
  for java_bin in "${JAVA_HOME:-/nonexistent}/bin/java" "$TOOLS_DIR/jdk-17/bin/java" \
                  "$(readlink -f "$(command -v java 2>/dev/null)" 2>/dev/null)"; do
    [ -x "$java_bin" ] || continue
    m="$(java_major "$java_bin")"
    if [[ "$m" =~ ^[0-9]+$ ]] && (( m >= 17 && m <= 25 )); then
      JAVA_HOME="$(cd "$(dirname "$java_bin")/.." && pwd)"
      found=1
      break
    fi
  done
  if [ "$found" -eq 0 ]; then
    case "$(uname -m)" in
      x86_64) arch=x64 ;;
      aarch64|arm64) arch=aarch64 ;;
      *) die "Unsupported CPU type $(uname -m) for the JDK download" ;;
    esac
    url="https://api.adoptium.net/v3/binary/latest/17/ga/linux/$arch/jdk/hotspot/normal/eclipse"
    log "Java 17 not found; downloading Temurin JDK 17 into $TOOLS_DIR/jdk-17"
    rm -rf "$TOOLS_DIR/jdk-17" "$TOOLS_DIR/jdk17.tar.gz"
    curl -fL --retry 3 -o "$TOOLS_DIR/jdk17.tar.gz" "$url" || die "JDK download failed from $url"
    mkdir -p "$TOOLS_DIR/jdk-17"
    tar -xzf "$TOOLS_DIR/jdk17.tar.gz" -C "$TOOLS_DIR/jdk-17" --strip-components=1
    rm -f "$TOOLS_DIR/jdk17.tar.gz"
    JAVA_HOME="$TOOLS_DIR/jdk-17"
  fi
  export JAVA_HOME
  export PATH="$JAVA_HOME/bin:$PATH"
  log "Using Java $(java_major "$JAVA_HOME/bin/java") at $JAVA_HOME"

  # The MTA pom sets maven.compiler.release=17 without pinning the compiler
  # plugin. Maven before 3.9 defaults to compiler plugin 3.1, which ignores
  # that setting and fails on Java 17, so an older system Maven is not used.
  local have_mvn=0 mvn_version
  if command -v mvn >/dev/null 2>&1; then
    mvn_version=$(mvn -v 2>/dev/null | awk '/Apache Maven/ { print $3; exit }')
    case "$mvn_version" in
      3.9.*|3.1[0-9].*|4.*) have_mvn=1 ;;
      *) log "System Maven ${mvn_version:-unknown} is older than 3.9; using a local Maven instead" ;;
    esac
  fi
  if [ "$have_mvn" -eq 0 ]; then
    local mv=3.9.9
    if [ ! -x "$TOOLS_DIR/apache-maven-$mv/bin/mvn" ]; then
      log "Maven not found; downloading Maven $mv into $TOOLS_DIR"
      curl -fL --retry 3 -o "$TOOLS_DIR/maven.tar.gz" \
        "https://archive.apache.org/dist/maven/maven-3/$mv/binaries/apache-maven-$mv-bin.tar.gz" \
        || die "Maven download failed"
      tar -xzf "$TOOLS_DIR/maven.tar.gz" -C "$TOOLS_DIR"
      rm -f "$TOOLS_DIR/maven.tar.gz"
    fi
    export PATH="$TOOLS_DIR/apache-maven-$mv/bin:$PATH"
  fi
  log "Using $(mvn -v 2>/dev/null | head -1)"
}

# Run a HiveQL file. Extra arguments are passed before -f (for --hivevar ...).
# Usage: hive_file <file.sql> [--hivevar k=v ...]
hive_file() {
  local file="$1"; shift
  if [ -n "$HIVE_CMD" ]; then
    $HIVE_CMD "$@" -f "$file"
  elif command -v hive >/dev/null 2>&1; then
    hive "$@" -f "$file"
  else
    beeline -u "$HIVE_JDBC_URL" -n "$(whoami)" "$@" -f "$file"
  fi
}

# Run a query file and write its result as tab-separated text with a header.
# Usage: hive_query_tsv <file.sql> <out.tsv> [--hivevar k=v ...]
hive_query_tsv() {
  local file="$1" out="$2"; shift 2
  local cmd="${HIVE_CMD:-}"
  if [ -z "$cmd" ]; then
    if command -v hive >/dev/null 2>&1; then cmd="hive"
    else cmd="beeline -u $HIVE_JDBC_URL -n $(whoami)"; fi
  fi
  case "$cmd" in
    *beeline*) $cmd --silent=true --showHeader=true --outputformat=tsv2 \
                 --hiveconf hive.resultset.use.unique.column.names=false "$@" -f "$file" > "$out" ;;
    *)         $cmd -S --hiveconf hive.cli.print.header=true \
                 --hiveconf hive.resultset.use.unique.column.names=false "$@" -f "$file" > "$out" ;;
  esac
}

# Run a Trino query file and write tab-separated text with a header.
# The trino command on NYU Dataproc always uses a schema named after the login
# and ignores --schema, so the analysis table is written out in full
# (catalog.database.table) in a copy of the query before it is sent.
trino_query_tsv() {
  local file="$1" out="$2"
  local qualified="$WORK_DIR/$(basename "$file" .sql).trino.sql"
  sed -E "s/(^|[^a-z_.])borough_hour_analysis([^a-z_]|\$)/\1$TRINO_CATALOG.$HIVE_DB.borough_hour_analysis\2/g" \
    "$file" > "$qualified"
  $TRINO_CMD --server "$TRINO_SERVER" --catalog "$TRINO_CATALOG" \
    --user "$(whoami)" --output-format TSV_HEADER --file "$qualified" > "$out"
}
