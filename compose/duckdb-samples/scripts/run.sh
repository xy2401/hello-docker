#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
ROOT_DIR="$(pwd)"
OUT_DIR="$ROOT_DIR/output"
VER_DIR="$OUT_DIR/.verification"
mkdir -p "$VER_DIR"

DB_PATH="/tmp/analytics_lab.duckdb"
RUN_ID="$(date -u +%Y%m%dT%H%M%SZ)-$$"
DUCKDB_VER="$(duckdb --version | awk '{print $1}')"

snapshot_counts() {
  duckdb "$DB_PATH" -json -c "
    SELECT
      (SELECT COUNT(*) FROM orders) AS orders,
      (SELECT COUNT(*) FROM api_events) AS api_events,
      (SELECT COUNT(*) FROM quotes) AS quotes,
      (SELECT COUNT(*) FROM trades) AS trades,
      (SELECT COUNT(*) FROM product_sales) AS product_sales,
      (SELECT COUNT(*) FROM sensor_readings) AS sensor_readings,
      (SELECT COUNT(*) FROM inventory) AS inventory,
      (SELECT SUM(stock) FROM inventory) AS inventory_sum;
  "
}

BEFORE_COUNTS="$(snapshot_counts)"
rm -f "$OUT_DIR"/*.sql.json "$OUT_DIR"/summary.json "$VER_DIR"/*

CASES=(
  "01-nulls-last-in-list"
  "02-group-by-all-hll-gapfill"
  "03-asof-join-quotes"
  "04-qualify-topn"
  "05-window-ignore-nulls-locf"
  "06-list-lambda-same-element"
  "07-unnest-preserve-empty"
  "08-merge-returning-action"
)

for id in "${CASES[@]}"; do
  sql_file="input/${id}.sql"
  base_name="${id}.sql"
  raw_out="$VER_DIR/${base_name}.raw.json"
  plan_raw="$VER_DIR/${base_name}.plan.raw.json"

  echo "执行 ${base_name}……"
  raw_sql="$(sed '/^[[:space:]]*--/d' "$sql_file")"

  if [[ "$id" == "08-merge-returning-action" ]]; then
    rm -f /tmp/analytics_dml1.duckdb /tmp/analytics_dml2.duckdb
    cp "$DB_PATH" /tmp/analytics_dml1.duckdb
    cp "$DB_PATH" /tmp/analytics_dml2.duckdb
    duckdb /tmp/analytics_dml1.duckdb -json -c "$raw_sql" >"$raw_out"
    duckdb /tmp/analytics_dml2.duckdb -json -c "EXPLAIN ANALYZE ${raw_sql}" >"$plan_raw"
    rm -f /tmp/analytics_dml1.duckdb /tmp/analytics_dml2.duckdb
  else
    duckdb "$DB_PATH" -json -c "$raw_sql" >"$raw_out"
    duckdb "$DB_PATH" -json -c "EXPLAIN ANALYZE ${raw_sql}" >"$plan_raw"
  fi
done

AFTER_COUNTS="$(snapshot_counts)"
if [[ "$BEFORE_COUNTS" != "$AFTER_COUNTS" ]]; then
  echo "种子数据在执行前后发生变化，校验失败！" >&2
  exit 1
fi

cat >"$VER_DIR/run-meta.json" <<EOF
{
  "runId": "${RUN_ID}",
  "version": "${DUCKDB_VER}",
  "before": ${BEFORE_COUNTS},
  "after": ${AFTER_COUNTS}
}
EOF

echo "{\"status\":\"captured\",\"version\":\"${DUCKDB_VER}\"}"
