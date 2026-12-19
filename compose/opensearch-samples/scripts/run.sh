#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
ROOT_DIR="$(pwd)"
OUT_DIR="$ROOT_DIR/output"
VER_DIR="$OUT_DIR/.verification"
mkdir -p "$VER_DIR"

OS_URL="http://127.0.0.1:9200"
RUN_ID="$(date -u +%Y%m%dT%H%M%SZ)-$$"
ROOT_INFO="$(curl -fsS "${OS_URL}/")"

snapshot_counts() {
  curl -fsS "${OS_URL}/catalog_orders/_count"
}

BEFORE_COUNTS="$(snapshot_counts)"
rm -f "$OUT_DIR"/*.json "$VER_DIR"/*

CASES=(
  "01-bool-filter-search-after"
  "02-date-histogram-hll"
  "03-numeric-range-histogram"
  "04-terms-top-hits"
  "05-field-collapse-top1"
  "06-nested-same-element"
  "07-flat-object-dynamic-labels"
  "08-wildcard-and-bm25"
)

for id in "${CASES[@]}"; do
  in_file="input/${id}.json"
  resp_file="$VER_DIR/${id}.resp.json"
  prof_file="$VER_DIR/${id}.profile.json"

  echo "执行 ${id}.json……"
  curl -fsS -X POST "${OS_URL}/catalog_orders/_search" \
    -H 'Content-Type: application/json' \
    --data-binary @"$in_file" >"$resp_file"

  curl -fsS -X POST "${OS_URL}/catalog_orders/_cache/clear" >/dev/null

  sed '1s/^[[:space:]]*{/{\n  "profile": true,/' "$in_file" \
    | curl -fsS -X POST "${OS_URL}/catalog_orders/_search" \
        -H 'Content-Type: application/json' \
        --data-binary @- >"$prof_file"
done

AFTER_COUNTS="$(snapshot_counts)"
if [[ "$BEFORE_COUNTS" != "$AFTER_COUNTS" ]]; then
  echo "种子文档数量在执行前后发生变化，校验失败！" >&2
  exit 1
fi

cat >"$VER_DIR/run-meta.json" <<EOF
{
  "runId": "${RUN_ID}",
  "rootInfo": ${ROOT_INFO},
  "before": ${BEFORE_COUNTS},
  "after": ${AFTER_COUNTS}
}
EOF

echo "{\"status\":\"captured\",\"cases\":8}"
