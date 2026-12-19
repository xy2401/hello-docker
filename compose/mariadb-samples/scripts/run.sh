#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
ROOT_DIR="$(pwd)"
OUT_DIR="$ROOT_DIR/output"
VER_DIR="$OUT_DIR/.verification"
mkdir -p "$VER_DIR"

export MYSQL_PWD="${MARIADB_ROOT_PASSWORD:-example}"
MARIADB_DB="${MARIADB_DATABASE:-shop_lab}"

RUN_ID="$(date -u +%Y%m%dT%H%M%SZ)-$$"
MARIADB_VERSION="$(mariadb -h 127.0.0.1 -uroot --protocol=tcp -Nse "SELECT VERSION();")"
CLIENT_VERSION="$(mariadb --version | awk '{print $3}' | tr -d ',')"

snapshot_counts() {
  mariadb -h 127.0.0.1 -uroot --protocol=tcp -D "$MARIADB_DB" -Nse "
    SELECT JSON_OBJECT(
      'customers', (SELECT COUNT(*) FROM customers),
      'orders', (SELECT COUNT(*) FROM orders),
      'leaderboard', (SELECT COUNT(*) FROM leaderboard),
      'api_logs', (SELECT COUNT(*) FROM api_logs),
      'categories', (SELECT COUNT(*) FROM categories),
      'product_sales', (SELECT COUNT(*) FROM product_sales),
      'api_quotas', (SELECT COUNT(*) FROM api_quotas)
    );
  "
}

BEFORE_COUNTS="$(snapshot_counts)"
rm -f "$OUT_DIR"/*.sql.json "$OUT_DIR"/summary.json "$VER_DIR"/*

CASES=(
  "01-null-safe-keyset"
  "02-fetch-with-ties"
  "03-seq-engine-gapfill"
  "04-window-topn"
  "05-recursive-cte-cast"
  "06-json-virtual-col-index"
  "07-json-table-unnest"
  "08-upsert-returning"
)

for id in "${CASES[@]}"; do
  sql_file="input/${id}.sql"
  base_name="${id}.sql"
  xml_file="$VER_DIR/${base_name}.xml"
  plan_file="$VER_DIR/${base_name}.plan.json"

  echo "执行 ${base_name}……"
  raw_sql="$(sed '/^[[:space:]]*--/d' "$sql_file")"

  if [[ "$id" == "08-upsert-returning" ]]; then
    mariadb -h 127.0.0.1 -uroot --protocol=tcp --default-character-set=utf8mb4 --xml -D "$MARIADB_DB" \
      -e "SET time_zone = '+00:00'; START TRANSACTION; ${raw_sql} ROLLBACK;" >"$xml_file"

    if ! mariadb -h 127.0.0.1 -uroot --protocol=tcp --default-character-set=utf8mb4 --raw -Nse \
      "USE ${MARIADB_DB}; SET time_zone = '+00:00'; START TRANSACTION; ANALYZE FORMAT=JSON ${raw_sql} ROLLBACK;" >"$plan_file" 2>/dev/null; then
      dml_no_returning="$(printf '%s\n' "$raw_sql" | sed '/^[[:space:]]*RETURNING /d' | sed '$s/[[:space:]]*$/;/')"
      mariadb -h 127.0.0.1 -uroot --protocol=tcp --default-character-set=utf8mb4 --raw -Nse \
        "USE ${MARIADB_DB}; SET time_zone = '+00:00'; START TRANSACTION; ANALYZE FORMAT=JSON ${dml_no_returning} ROLLBACK;" >"$plan_file"
    fi
  else
    mariadb -h 127.0.0.1 -uroot --protocol=tcp --default-character-set=utf8mb4 --xml -D "$MARIADB_DB" \
      -e "SET time_zone = '+00:00'; ${raw_sql}" >"$xml_file"

    mariadb -h 127.0.0.1 -uroot --protocol=tcp --default-character-set=utf8mb4 --raw -Nse \
      "USE ${MARIADB_DB}; SET time_zone = '+00:00'; ANALYZE FORMAT=JSON ${raw_sql}" >"$plan_file"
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
  "version": "${MARIADB_VERSION}",
  "clientVersion": "${CLIENT_VERSION}",
  "before": ${BEFORE_COUNTS},
  "after": ${AFTER_COUNTS}
}
EOF

echo "{\"status\":\"captured\",\"version\":\"${MARIADB_VERSION}\"}"
