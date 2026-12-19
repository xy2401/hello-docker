#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
ROOT_DIR="$(pwd)"
OUT_DIR="$ROOT_DIR/output"
VER_DIR="$OUT_DIR/.verification"
mkdir -p "$VER_DIR"

DB_PATH="/tmp/shop_lab.sqlite"
RUN_ID="$(date -u +%Y%m%dT%H%M%SZ)-$$"
SQLITE_VER="$(sqlite3 --version | awk '{print $1}')"

snapshot_counts() {
  sqlite3 "$DB_PATH" "
    SELECT json_object(
      'orders', (SELECT COUNT(*) FROM orders),
      'api_logs', (SELECT COUNT(*) FROM api_logs),
      'ledger_local', (SELECT COUNT(*) FROM ledger_local),
      'ledger_gateway', (SELECT COUNT(*) FROM ledger_gateway),
      'category_edges', (SELECT COUNT(*) FROM category_edges),
      'product_sales', (SELECT COUNT(*) FROM product_sales),
      'feature_flags', (SELECT COUNT(*) FROM feature_flags),
      'flag_audit_refs', (SELECT COUNT(*) FROM flag_audit_refs),
      'kb_docs', (SELECT COUNT(*) FROM kb_docs)
    );
  "
}

BEFORE_COUNTS="$(snapshot_counts)"
rm -f "$OUT_DIR"/*.sql.json "$OUT_DIR"/summary.json "$VER_DIR"/*

CASES=(
  "01-keyset-nulls-last"
  "02-filter-recursive-gapfill"
  "03-full-outer-join"
  "04-recursive-cycle-path"
  "05-window-frames-topn"
  "06-json-each-same-element"
  "07-upsert-returning"
  "08-fts5-trigram-chinese"
)

TIMINGS_JSON="{"
FIRST=1

for id in "${CASES[@]}"; do
  sql_file="input/${id}.sql"
  base_name="${id}.sql"
  raw_out="$VER_DIR/${base_name}.raw.json"
  eqp_out="$VER_DIR/${base_name}.eqp.json"

  echo "执行 ${base_name}……"
  raw_sql="$(sed '/^[[:space:]]*--/d' "$sql_file")"

  target_db="$DB_PATH"
  if [[ "$id" == "07-upsert-returning" ]]; then
    target_db="/tmp/shop_lab_dml.sqlite"
    rm -f "$target_db" "${target_db}-wal" "${target_db}-shm"
    cp "$DB_PATH" "$target_db"
  fi

  sqlite3 -json "$target_db" "PRAGMA foreign_keys = ON; EXPLAIN QUERY PLAN ${raw_sql}" >"$eqp_out"

  start_ns="$(date +%s%N)"
  sqlite3 -json "$target_db" "PRAGMA foreign_keys = ON; ${raw_sql}" >"$raw_out"
  end_ns="$(date +%s%N)"

  if [[ "$id" == "07-upsert-returning" ]]; then
    audit_left="$(sqlite3 "$target_db" "SELECT COUNT(*) FROM flag_audit_refs;")"
    rm -f "$target_db" "${target_db}-wal" "${target_db}-shm"
    if [[ "$audit_left" != "1" ]]; then
      echo "ON CONFLICT 意外触发了外键级联删除！" >&2
      exit 1
    fi
  fi

  elapsed_ms="$(awk -v s="$start_ns" -v e="$end_ns" 'BEGIN { printf "%.3f", (e - s) / 1000000.0 }')"
  if [[ "$FIRST" -eq 1 ]]; then
    TIMINGS_JSON="${TIMINGS_JSON}\"${id}\":${elapsed_ms}"
    FIRST=0
  else
    TIMINGS_JSON="${TIMINGS_JSON},\"${id}\":${elapsed_ms}"
  fi
done
TIMINGS_JSON="${TIMINGS_JSON}}"

AFTER_COUNTS="$(snapshot_counts)"
if [[ "$BEFORE_COUNTS" != "$AFTER_COUNTS" ]]; then
  echo "种子数据在执行前后发生变化，校验失败！" >&2
  exit 1
fi

cat >"$VER_DIR/run-meta.json" <<EOF
{
  "runId": "${RUN_ID}",
  "version": "${SQLITE_VER}",
  "before": ${BEFORE_COUNTS},
  "after": ${AFTER_COUNTS},
  "timings": ${TIMINGS_JSON}
}
EOF

echo "{\"status\":\"captured\",\"version\":\"${SQLITE_VER}\"}"
