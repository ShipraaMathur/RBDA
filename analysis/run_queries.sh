#!/usr/bin/env bash
# Run the analysis queries in analysis/queries/ and save each result as a
# tab-separated file in analysis/results/ (Trino) or analysis/results_hive/ (Hive),
# for example q01_category_summary.tsv.
# The queries are written in SQL that both Trino and Hive accept.
#
# Usage:
#   bash analysis/run_queries.sh                     # every query, with Trino
#   QUERY_ENGINE=hive bash analysis/run_queries.sh   # the same queries in Hive
#   bash analysis/run_queries.sh q01 q08             # only some queries
set -o pipefail
. "$(dirname "$0")/pipelines/common.sh"

if [ "$QUERY_ENGINE" = "trino" ] && ! command -v "$TRINO_CMD" >/dev/null 2>&1; then
  die "$TRINO_CMD not found. Set TRINO_CMD, or run the queries in Hive with QUERY_ENGINE=hive."
fi

files=()
if [ $# -gt 0 ]; then
  for prefix in "$@"; do files+=("$ANALYSIS_DIR"/queries/"$prefix"*.sql); done
else
  files=("$ANALYSIS_DIR"/queries/q*.sql)
fi

failed=0
for sql in "${files[@]}"; do
  [ -f "$sql" ] || { warn "no query matches $sql"; failed=1; continue; }
  name=$(basename "$sql" .sql)
  out="$RESULTS_DIR/$name.tsv"
  start=$(date +%s)
  if [ "$QUERY_ENGINE" = "hive" ]; then
    tmp="$WORK_DIR/$name.hive.sql"
    { echo "USE $HIVE_DB;"; cat "$sql"; } > "$tmp"
    hive_query_tsv "$tmp" "$out" 2>"$LOG_DIR/query_$name.log"
  else
    trino_query_tsv "$sql" "$out" 2>"$LOG_DIR/query_$name.log"
  fi
  status=$?
  if [ $status -eq 0 ] && [ -s "$out" ]; then
    printf '  %-36s %6d rows  %4ds  -> %s\n' "$name" "$(( $(wc -l < "$out") - 1 ))" \
      "$(( $(date +%s) - start ))" "${out#"$RBDA_REPO"/}"
  else
    warn "$name failed (see $LOG_DIR/query_$name.log)"
    failed=1
  fi
done

if [ -f "$RESULTS_DIR/q01_category_summary.tsv" ]; then
  echo
  echo "== Weather category summary (${RESULTS_DIR#"$RBDA_REPO"/}/q01_category_summary.tsv)"
  if command -v column >/dev/null 2>&1; then
    cut -f1,3,7,11,13,14 "$RESULTS_DIR/q01_category_summary.tsv" | column -t -s $'\t'
  else
    cut -f1,3,7,11,13,14 "$RESULTS_DIR/q01_category_summary.tsv"
  fi
fi
exit $failed
