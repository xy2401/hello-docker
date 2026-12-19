#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
ROOT_DIR="$(pwd)"
OUT_DIR="$ROOT_DIR/output"
VER_DIR="$OUT_DIR/.verification"
mkdir -p "$VER_DIR"

export NLS_LANG="${NLS_LANG:-AMERICAN_AMERICA.AL32UTF8}"
ORA_PWD="${ORACLE_PWD:-HelloSql2026}"
APP_CONN="shop_lab/${ORA_PWD}@//127.0.0.1:1521/FREEPDB1"

RUN_ID="$(date -u +%Y%m%dT%H%M%SZ)-$$"
ORA_BANNER="$(sqlplus -s -L "$APP_CONN" <<'SQL' | tr -d '\r' | sed '/^[[:space:]]*$/d' | head -n 1
SET PAGESIZE 0 FEEDBACK OFF HEADING OFF LINESIZE 500 TRIMSPOOL ON
SELECT banner FROM v$version;
EXIT;
SQL
)"
SQLPLUS_VER="$(sqlplus -V | tr -d '\r' | sed '/^[[:space:]]*$/d' | head -n 1)"

snapshot_counts() {
  sqlplus -s -L "$APP_CONN" <<'SQL' | tr -d '\r\n'
SET PAGESIZE 0 FEEDBACK OFF HEADING OFF LINESIZE 32767 LONG 1000000 LONGCHUNKSIZE 1000000 TRIMSPOOL ON
SELECT JSON_SERIALIZE(
  JSON_OBJECT(
    'orders' VALUE (SELECT COUNT(*) FROM orders),
    'api_logs' VALUE (SELECT COUNT(*) FROM api_logs),
    'product_sales' VALUE (SELECT COUNT(*) FROM product_sales),
    'category_edges' VALUE (SELECT COUNT(*) FROM category_edges),
    'sensor_readings' VALUE (SELECT COUNT(*) FROM sensor_readings),
    'inventory' VALUE (SELECT COUNT(*) FROM inventory),
    'inventory_sum' VALUE (SELECT SUM(stock) FROM inventory)
    RETURNING JSON
  )
  RETURNING VARCHAR2(4000)
) FROM dual;
EXIT;
SQL
}

BEFORE_COUNTS="$(snapshot_counts)"
rm -f "$OUT_DIR"/*.sql.json "$OUT_DIR"/summary.json "$VER_DIR"/*

CASES=(
  "01-empty-string-decode-keyset"
  "02-filter-hll-connect-by-gapfill"
  "03-width-bucket-keep-dense-rank"
  "04-qualify-group-topn"
  "05-connect-by-nocycle-hierarchy"
  "06-window-ignore-nulls-locf"
  "07-oson-json-table-exists"
  "08-merge-upsert-json-transform"
)

for id in "${CASES[@]}"; do
  sql_file="input/${id}.sql"
  base_name="${id}.sql"
  raw_json_file="$VER_DIR/${base_name}.raw.json"
  plan_file="$VER_DIR/${base_name}.plan.txt"

  echo "执行 ${base_name}……"
  raw_sql="$(sed '/^[[:space:]]*--/d' "$sql_file")"
  raw_sql_no_semi="$(printf '%s\n' "$raw_sql" | sed '$s/;[[:space:]]*$//')"

  # 1. 真实运行并采集 DBMS_XPLAN.DISPLAY_CURSOR(NULL, NULL, 'ALLSTATS LAST')，末尾统一 ROLLBACK
  cat >/tmp/ora_plan.sql <<SQL
WHENEVER SQLERROR EXIT SQL.SQLCODE
SET SERVEROUTPUT OFF FEEDBACK OFF HEADING OFF PAGESIZE 0 LINESIZE 400 TRIMSPOOL ON TAB OFF TERMOUT OFF
ALTER SESSION SET statistics_level = ALL;
${raw_sql}
SPOOL ${plan_file}
SELECT plan_table_output FROM TABLE(DBMS_XPLAN.DISPLAY_CURSOR(NULL, NULL, 'ALLSTATS LAST'));
SPOOL OFF
ROLLBACK;
EXIT;
SQL
  sqlplus -s -L "$APP_CONN" @/tmp/ora_plan.sql >/dev/null
  rm -f /tmp/ora_plan.sql

  # 2. 采集类型化 JSON 结果（DML 案例在同一事务内查询合并后的目标表行并 ROLLBACK）
  if [[ "$id" == "08-merge-upsert-json-transform" ]]; then
    cat >/tmp/ora_json.sql <<SQL
WHENEVER SQLERROR EXIT SQL.SQLCODE
SET SERVEROUTPUT OFF FEEDBACK OFF HEADING OFF PAGESIZE 0 LINESIZE 32767 LONG 1000000 LONGCHUNKSIZE 1000000 TRIMSPOOL ON TERMOUT OFF
${raw_sql}
SPOOL ${raw_json_file}
SELECT COALESCE(
  JSON_SERIALIZE(JSON_ARRAYAGG(row_json ORDER BY rn RETURNING JSON) RETURNING CLOB),
  TO_CLOB('[]')
)
FROM (
  SELECT ROWNUM AS rn, JSON_OBJECT(q.* NULL ON NULL RETURNING JSON) AS row_json
  FROM (
    SELECT
      sku,
      stock,
      meta,
      TO_CHAR(updated_at, 'YYYY-MM-DD HH24:MI:SS') AS updated_at
    FROM inventory
    ORDER BY sku
  ) q
);
SPOOL OFF
ROLLBACK;
EXIT;
SQL
  else
    cat >/tmp/ora_json.sql <<SQL
WHENEVER SQLERROR EXIT SQL.SQLCODE
SET SERVEROUTPUT OFF FEEDBACK OFF HEADING OFF PAGESIZE 0 LINESIZE 32767 LONG 1000000 LONGCHUNKSIZE 1000000 TRIMSPOOL ON TERMOUT OFF
SPOOL ${raw_json_file}
SELECT COALESCE(
  JSON_SERIALIZE(JSON_ARRAYAGG(row_json ORDER BY rn RETURNING JSON) RETURNING CLOB),
  TO_CLOB('[]')
)
FROM (
  SELECT ROWNUM AS rn, JSON_OBJECT(q.* NULL ON NULL RETURNING JSON) AS row_json
  FROM (
${raw_sql_no_semi}
  ) q
);
SPOOL OFF
EXIT;
SQL
  fi
  sqlplus -s -L "$APP_CONN" @/tmp/ora_json.sql >/dev/null
  rm -f /tmp/ora_json.sql
done

AFTER_COUNTS="$(snapshot_counts)"
if [[ "$BEFORE_COUNTS" != "$AFTER_COUNTS" ]]; then
  echo "种子数据在执行前后发生变化，校验失败！" >&2
  exit 1
fi

cat >"$VER_DIR/run-meta.json" <<EOF
{
  "runId": "${RUN_ID}",
  "banner": "${ORA_BANNER}",
  "clientVersion": "${SQLPLUS_VER}",
  "before": ${BEFORE_COUNTS},
  "after": ${AFTER_COUNTS}
}
EOF

echo "{\"status\":\"captured\",\"banner\":\"${ORA_BANNER}\"}"
