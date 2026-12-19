#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
ROOT_DIR="$(pwd)"
OUT_DIR="$ROOT_DIR/output"
VER_DIR="$OUT_DIR/.verification"
mkdir -p "$VER_DIR"

CRDB_SQL=(cockroach sql --insecure --host=127.0.0.1:26257 --database=shop_lab)
RUN_ID="$(date -u +%Y%m%dT%H%M%SZ)-$$"
CRDB_VER="$("${CRDB_SQL[@]}" --format=tsv --execute="SELECT version();" | sed -n '2p' | tr -d '\r')"

snapshot_counts() {
  "${CRDB_SQL[@]}" --format=raw --execute="
    SELECT json_build_object(
      'customers', (SELECT count(*) FROM customers),
      'orders', (SELECT count(*) FROM orders),
      'api_logs', (SELECT count(*) FROM api_logs),
      'category_edges', (SELECT count(*) FROM category_edges),
      'product_sales', (SELECT count(*) FROM product_sales),
      'api_quotas', (SELECT count(*) FROM api_quotas),
      'quotas_sum', (SELECT sum(used_calls) FROM api_quotas)
    )::STRING;
  " | awk '/^\{/ && !seen {print; seen=1}'
}

BEFORE_COUNTS="$(snapshot_counts)"
rm -f "$OUT_DIR"/*.sql.json "$OUT_DIR"/summary.json "$VER_DIR"/*

CASES=(
  "01-covering-storing-keyset"
  "02-null-order-divergence"
  "03-filter-gapfill-series"
  "04-lateral-top-orders"
  "05-recursive-cte-hierarchy"
  "06-as-of-system-time-topn"
  "07-jsonb-inverted-index"
  "08-native-upsert-returning"
)

for id in "${CASES[@]}"; do
  sql_file="input/${id}.sql"
  base_name="${id}.sql"
  raw_out="$VER_DIR/${base_name}.raw.json"
  plan_file="$VER_DIR/${base_name}.plan.txt"

  echo "执行 ${base_name}……"
  raw_sql="$(sed '/^[[:space:]]*--/d' "$sql_file" | sed '$s/;[[:space:]]*$//')"

  if [[ "$id" == "08-native-upsert-returning" ]]; then
    "${CRDB_SQL[@]}" --format=raw <<SQL | awk '/^\[/ && !seen {print; seen=1}' >"$raw_out"
SET TIME ZONE 'UTC';
BEGIN;
WITH __dml AS (
${raw_sql}
)
SELECT COALESCE(jsonb_agg(to_jsonb(__dml))::STRING, '[]') FROM __dml;
ROLLBACK;
SQL

    "${CRDB_SQL[@]}" --format=table <<SQL >"$plan_file"
SET TIME ZONE 'UTC';
BEGIN;
EXPLAIN ANALYZE
${raw_sql};
ROLLBACK;
SQL
  else
    if grep -qi "AS OF SYSTEM TIME" <<<"$raw_sql"; then
      inner_no_aost="$(printf '%s\n' "$raw_sql" | sed "s/AS OF SYSTEM TIME '-1s'//I")"
      aost_clause="AS OF SYSTEM TIME '-1s'"
    else
      inner_no_aost="$raw_sql"
      aost_clause=""
    fi
    "${CRDB_SQL[@]}" --format=raw <<SQL | awk '/^\[/ && !seen {print; seen=1}' >"$raw_out"
SET TIME ZONE 'UTC';
SELECT COALESCE(jsonb_agg(to_jsonb(__q))::STRING, '[]')
FROM (
${inner_no_aost}
) AS __q ${aost_clause};
SQL

    "${CRDB_SQL[@]}" --format=table <<SQL >"$plan_file"
SET TIME ZONE 'UTC';
EXPLAIN ANALYZE
${raw_sql};
SQL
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
  "version": "${CRDB_VER}",
  "before": ${BEFORE_COUNTS},
  "after": ${AFTER_COUNTS}
}
EOF

echo "{\"status\":\"captured\",\"version\":\"${CRDB_VER}\"}"
