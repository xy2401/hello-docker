#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
ROOT_DIR="$(pwd)"
OUT_DIR="$ROOT_DIR/output"
VER_DIR="$OUT_DIR/.verification"
mkdir -p "$VER_DIR"

SA_PWD="${MSSQL_SA_PASSWORD:-Hello_sql_2026!}"
if [[ -x /opt/mssql-tools18/bin/sqlcmd ]]; then
  SQLCMD=(/opt/mssql-tools18/bin/sqlcmd -S 127.0.0.1 -U sa -P "$SA_PWD" -C -I -b)
  TOOL_VER="sqlcmd (mssql-tools18)"
else
  SQLCMD=(/opt/mssql-tools/bin/sqlcmd -S 127.0.0.1 -U sa -P "$SA_PWD" -I -b)
  TOOL_VER="sqlcmd (mssql-tools)"
fi

RUN_ID="$(date -u +%Y%m%dT%H%M%SZ)-$$"
MSSQL_VER="$("${SQLCMD[@]}" -d shop_lab -h -1 -W -Q "SET NOCOUNT ON; SELECT CONCAT(CAST(SERVERPROPERTY('ProductVersion') AS VARCHAR(32)), ' (', CAST(SERVERPROPERTY('Edition') AS VARCHAR(64)), ')');" | head -n 1 | tr -d '\r')"

snapshot_counts() {
  "${SQLCMD[@]}" -d shop_lab -y 0 -Q "
    SET NOCOUNT ON;
    SELECT
      (SELECT COUNT(*) FROM dbo.customers) AS customers,
      (SELECT COUNT(*) FROM dbo.orders) AS orders,
      (SELECT COUNT(*) FROM dbo.api_logs) AS api_logs,
      (SELECT COUNT(*) FROM dbo.category_edges) AS category_edges,
      (SELECT COUNT(*) FROM dbo.sensor_readings) AS sensor_readings,
      (SELECT COUNT(*) FROM dbo.product_sales) AS product_sales,
      (SELECT COUNT(*) FROM dbo.inventory) AS inventory,
      (SELECT SUM(stock) FROM dbo.inventory) AS inventory_sum
    FOR JSON PATH, WITHOUT_ARRAY_WRAPPER;
  " | tr -d '\r\n'
}

BEFORE_COUNTS="$(snapshot_counts)"
rm -f "$OUT_DIR"/*.sql.json "$OUT_DIR"/summary.json "$VER_DIR"/*

CASES=(
  "01-or-keyset-pagination"
  "02-date-bucket-hll-gapfill"
  "03-outer-apply-top-orders"
  "04-recursive-cte-maxrecursion"
  "05-window-ignore-nulls"
  "06-openjson-same-element"
  "07-window-group-topn"
  "08-merge-holdlock-output"
)

for id in "${CASES[@]}"; do
  sql_file="input/${id}.sql"
  base_name="${id}.sql"
  json_raw="$VER_DIR/${base_name}.raw.json"
  xml_raw="$VER_DIR/${base_name}.showplan.raw"
  io_raw="$VER_DIR/${base_name}.io.txt"

  echo "执行 ${base_name}……"
  raw_sql="$(sed '/^[[:space:]]*--/d' "$sql_file")"

  if [[ "$id" == "08-merge-holdlock-output" ]]; then
    dml_into="$(printf '%s\n' "$raw_sql" | sed '$s/;[[:space:]]*$/ INTO @__out;/')"
    "${SQLCMD[@]}" -d shop_lab -y 0 >"$json_raw" <<SQL
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
BEGIN TRAN;
DECLARE @__out TABLE (
  merge_action NVARCHAR(16),
  sku VARCHAR(32),
  prev_stock INT NULL,
  new_stock INT,
  updated_at VARCHAR(19)
);
${dml_into}
SELECT merge_action, sku, prev_stock, new_stock, updated_at
FROM @__out
ORDER BY sku
FOR JSON PATH, INCLUDE_NULL_VALUES;
ROLLBACK TRAN;
SQL

    "${SQLCMD[@]}" -d shop_lab -y 0 -r 1 >/dev/null 2>"$io_raw" <<SQL
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
BEGIN TRAN;
SET STATISTICS IO, TIME ON;
${raw_sql}
SET STATISTICS IO, TIME OFF;
ROLLBACK TRAN;
SQL

    "${SQLCMD[@]}" -d shop_lab -y 0 >"$xml_raw" <<SQL
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
BEGIN TRAN;
SET STATISTICS XML ON;
${raw_sql}
SET STATISTICS XML OFF;
ROLLBACK TRAN;
SQL
  else
    if grep -q "OPTION[[:space:]]*(" <<<"$raw_sql"; then
      json_sql="$(printf '%s\n' "$raw_sql" | sed 's/OPTION[[:space:]]*(/FOR JSON PATH, INCLUDE_NULL_VALUES OPTION (/')"
    else
      json_sql="$(printf '%s\n' "$raw_sql" | sed '$s/;[[:space:]]*$/ FOR JSON PATH, INCLUDE_NULL_VALUES;/')"
    fi

    "${SQLCMD[@]}" -d shop_lab -y 0 >"$json_raw" <<SQL
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
${json_sql}
SQL

    "${SQLCMD[@]}" -d shop_lab -y 0 -r 1 >/dev/null 2>"$io_raw" <<SQL
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
SET STATISTICS IO, TIME ON;
${raw_sql}
SET STATISTICS IO, TIME OFF;
SQL

    "${SQLCMD[@]}" -d shop_lab -y 0 >"$xml_raw" <<SQL
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
SET STATISTICS XML ON;
${raw_sql}
SET STATISTICS XML OFF;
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
  "version": "${MSSQL_VER}",
  "clientVersion": "${TOOL_VER}",
  "before": ${BEFORE_COUNTS},
  "after": ${AFTER_COUNTS}
}
EOF

echo "{\"status\":\"captured\",\"version\":\"${MSSQL_VER}\"}"
