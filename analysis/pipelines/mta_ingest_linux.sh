#!/usr/bin/env bash
# Linux version of mta-data/scripts/ingest.sh. The original uses the macOS
# form of `date` (date -j -f ...), which does not exist on the Dataproc
# nodes. The download logic is the same: one Socrata API request per day,
# saved as one CSV per month, and a month is accepted only when its row count
# matches the API's own count.
#
#   bash analysis/pipelines/mta_ingest_linux.sh all [YEAR...]   # default 2023 2024, 6 months in parallel
#   bash analysis/pipelines/mta_ingest_linux.sh month YYYY MM
#
# Output: mta-data/data/mta_YYYY-MM.csv plus a .done marker per verified month,
# the same files the original script writes, so the rest of the MTA pipeline
# (scripts/project.sh and so on) runs unchanged.
# Optional: export SODA_APP_TOKEN=... to avoid API throttling.
set -euo pipefail

DS="wujg-7c2s"
HOST="https://data.ny.gov"
SELF="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
OUT_DIR="$(cd "$(dirname "$0")/../.." && pwd)/mta-data/data"
mkdir -p "$OUT_DIR"

COLS="transit_timestamp,transit_mode,station_complex_id,station_complex,borough,payment_method,fare_class_category,ridership,transfers,latitude,longitude"
TOKEN_HDR=()
[[ -n "${SODA_APP_TOKEN:-}" ]] && TOKEN_HDR=(-H "X-App-Token: $SODA_APP_TOKEN")

soda() { # $1 = urlencoded query string
  curl -fsSL --retry 10 --retry-delay 10 --retry-all-errors ${TOKEN_HDR[@]+"${TOKEN_HDR[@]}"} \
    "$HOST/resource/$DS.csv?$1"
}

case "${1:-}" in
  month)
    Y="${2:?year}"; M="$(printf %02d "$((10#${3:?month}))")"
    OUT="$OUT_DIR/mta_$Y-$M.csv"
    [[ -f "$OUT.done" ]] && { echo "$Y-$M already done" >&2; exit 0; }
    : > "$OUT"
    LAST=$(date -d "$Y-$M-01 +1 month -1 day" +%d)
    for D in $(seq -w 1 "$LAST"); do
      WHERE="transit_timestamp%20between%20'$Y-$M-${D}T00:00:00'%20and%20'$Y-$M-${D}T23:59:59.999'"
      TMP="$(mktemp)"
      soda "\$select=$COLS&\$where=$WHERE&\$order=:id&\$limit=500000" > "$TMP"
      if [[ ! -s "$OUT" ]]; then cat "$TMP" >> "$OUT"; else tail -n +2 "$TMP" >> "$OUT"; fi
      rm -f "$TMP"
    done
    WHERE="transit_timestamp%20between%20'$Y-$M-01T00:00:00'%20and%20'$Y-$M-${LAST}T23:59:59.999'"
    EXPECT=$(soda "\$select=count(*)&\$where=$WHERE" | tail -n1 | tr -d '"\r')
    GOT=$(( $(wc -l < "$OUT") - 1 ))
    if [[ "$EXPECT" == "$GOT" ]]; then
      touch "$OUT.done"; echo "$Y-$M ok ($GOT rows)" >&2
    else
      echo "$Y-$M MISMATCH: expected $EXPECT got $GOT" >&2; exit 1
    fi
    ;;
  all)
    shift
    YEARS=("$@"); [[ ${#YEARS[@]} -eq 0 ]] && YEARS=(2023 2024)
    for Y in "${YEARS[@]}"; do for M in 01 02 03 04 05 06 07 08 09 10 11 12; do echo "$Y $M"; done; done |
      xargs -P "${PARALLEL:-6}" -L 1 sh -c 'exec bash "$0" month "$1" "$2"' "$SELF"
    ;;
  *)
    sed -n '2,16p' "$0"; exit 1 ;;
esac
echo "Done. Files in $OUT_DIR" >&2
