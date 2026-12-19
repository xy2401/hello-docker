#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
ROOT_DIR="$(pwd)"
OUT_DIR="$ROOT_DIR/output"
VER_DIR="$OUT_DIR/.verification"
mkdir -p "$VER_DIR"

TIDB_HOST="${TIDB_HOST:-tidb}"
TIDB_PORT="${TIDB_PORT:-4000}"
TIDB_DB="${TIDB_DATABASE:-shop_lab}"
TIDB_URI="mysql://root@${TIDB_HOST}:${TIDB_PORT}/${TIDB_DB}"

RUN_ID="$(date -u +%Y%m%dT%H%M%SZ)-$$"
TIDB_VERSION="$(mysql -h "$TIDB_HOST" -P "$TIDB_PORT" -uroot --protocol=tcp -Nse "SELECT VERSION();")"

snapshot_counts() {
  mysql -h "$TIDB_HOST" -P "$TIDB_PORT" -uroot --protocol=tcp -D "$TIDB_DB" -Nse "
    SELECT JSON_OBJECT(
      'customers', (SELECT COUNT(*) FROM customers),
      'orders', (SELECT COUNT(*) FROM orders),
      'api_logs', (SELECT COUNT(*) FROM api_logs),
      'category_edges', (SELECT COUNT(*) FROM category_edges),
      'product_sales', (SELECT COUNT(*) FROM product_sales),
      'api_quotas', (SELECT COUNT(*) FROM api_quotas),
      'quotas_sum', (SELECT SUM(used_calls) FROM api_quotas)
    );
  "
}

BEFORE_COUNTS="$(snapshot_counts)"
rm -f "$OUT_DIR"/*.sql.json "$OUT_DIR"/summary.json "$VER_DIR"/*

CASES=(
  "01-null-safe-keyset"
  "02-nulls-last-ordering"
  "03-conditional-agg-gapfill"
  "04-window-topn-orders"
  "05-recursive-cte-hierarchy"
  "06-window-moving-frame"
  "07-json-multivalued-index"
  "08-upsert-pessimistic-txn"
)

export LC_ALL=C.UTF-8
for id in "${CASES[@]}"; do
  sql_file="input/${id}.sql"
  base_name="${id}.sql"
  raw_out="$VER_DIR/${base_name}.raw.json"
  plan_file="$VER_DIR/${base_name}.plan.txt"

  echo "执行 ${base_name}……"
  raw_sql="$(sed '/^[[:space:]]*--/d' "$sql_file")"

  if [[ "$id" == "08-upsert-pessimistic-txn" ]]; then
    mysqlsh --uri "$TIDB_URI" --no-password --sql --quiet-start=2 --result-format=json/array \
      -e "SET NAMES utf8mb4; SET time_zone = '+00:00'; BEGIN; ${raw_sql} SELECT app_id, daily_limit, used_calls, CAST(updated_at AS CHAR) AS updated_at FROM api_quotas ORDER BY app_id; ROLLBACK;" \
      | awk 'BEGIN{p=0} /^\[/{p=1} p{print}' >"$raw_out"

    mysql -h "$TIDB_HOST" -P "$TIDB_PORT" -uroot --protocol=tcp --default-character-set=utf8mb4 -D "$TIDB_DB" --table \
      -e "SET time_zone = '+00:00'; BEGIN; EXPLAIN ANALYZE ${raw_sql} ROLLBACK;" >"$plan_file"
  else
    mysqlsh --uri "$TIDB_URI" --no-password --sql --quiet-start=2 --result-format=json/array \
      -e "SET NAMES utf8mb4; SET time_zone = '+00:00'; ${raw_sql}" \
      | awk 'BEGIN{p=0} /^\[/{p=1} p{print}' >"$raw_out"

    mysql -h "$TIDB_HOST" -P "$TIDB_PORT" -uroot --protocol=tcp --default-character-set=utf8mb4 -D "$TIDB_DB" --table \
      -e "SET time_zone = '+00:00'; EXPLAIN ANALYZE ${raw_sql}" >"$plan_file"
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
  "version": "${TIDB_VERSION}",
  "before": ${BEFORE_COUNTS},
  "after": ${AFTER_COUNTS}
}
EOF

echo "{\"status\":\"captured\",\"version\":\"${TIDB_VERSION}\"}"
