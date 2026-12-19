#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
export NLS_LANG="${NLS_LANG:-AMERICAN_AMERICA.AL32UTF8}"
ORA_PWD="${ORACLE_PWD:-HelloSql2026}"
SYS_CONN="system/${ORA_PWD}@//127.0.0.1:1521/FREEPDB1"
APP_CONN="shop_lab/${ORA_PWD}@//127.0.0.1:1521/FREEPDB1"

echo "等待 Oracle AI Database 26ai FREEPDB1 就绪（最多 120 秒）……"
for ((i = 0; i < 120; i++)); do
  if printf 'SELECT 1 FROM dual;\nEXIT;\n' | sqlplus -s -L "$SYS_CONN" >/dev/null 2>&1; then
    break
  fi
  if (( i == 119 )); then
    echo "Oracle FREEPDB1 未能在 120 秒内就绪" >&2
    exit 1
  fi
  sleep 1
done

echo "创建 shop_lab 实验用户并授予执行计划视图读取权限……"
sqlplus -s -L "$SYS_CONN" <<SQL
WHENEVER SQLERROR EXIT SQL.SQLCODE
SET FEEDBACK OFF HEADING OFF PAGESIZE 0
BEGIN
  EXECUTE IMMEDIATE 'DROP USER shop_lab CASCADE';
EXCEPTION
  WHEN OTHERS THEN
    IF SQLCODE != -1918 THEN
      RAISE;
    END IF;
END;
/
CREATE TABLESPACE IF NOT EXISTS users
  DATAFILE '/tmp/shop_lab_users01.dbf' SIZE 32M
  AUTOEXTEND ON NEXT 16M MAXSIZE 512M
  SEGMENT SPACE MANAGEMENT AUTO;
CREATE USER shop_lab IDENTIFIED BY "${ORA_PWD}" DEFAULT TABLESPACE users QUOTA UNLIMITED ON users;
GRANT CONNECT, RESOURCE TO shop_lab;
GRANT SELECT ANY DICTIONARY TO shop_lab;
EXIT;
SQL

echo "初始化 Oracle 26ai shop_lab 确定性种子数据（含二进制 OSON JSON）与统计信息……"
sqlplus -s -L "$APP_CONN" <<'SQL'
WHENEVER SQLERROR EXIT SQL.SQLCODE
SET FEEDBACK OFF HEADING OFF PAGESIZE 0

CREATE TABLE orders (
  id NUMBER(19) PRIMARY KEY,
  customer_id NUMBER(19) NOT NULL,
  status VARCHAR2(16) NOT NULL,
  coupon_code VARCHAR2(32) NULL,
  total_cents NUMBER(10) NOT NULL,
  payload JSON NOT NULL,
  created_at TIMESTAMP(0) NOT NULL
);

CREATE INDEX idx_orders_cursor ON orders (status, created_at DESC, id DESC);

-- 注意：ELSE 分支直接写入空串 ''，Oracle 自动将其存为 NULL；id = 15 写入空 JSON 数组 []
INSERT INTO orders (id, customer_id, status, coupon_code, total_cents, payload, created_at)
SELECT
  lvl AS id,
  MOD(lvl - 1, 60) + 1 AS customer_id,
  CASE WHEN MOD(lvl, 7) = 0 THEN 'CANCELLED' WHEN MOD(lvl, 11) = 0 THEN 'PENDING' ELSE 'PAID' END AS status,
  CASE WHEN MOD(lvl, 3) = 0 THEN 'AUTUMN10' WHEN MOD(lvl, 8) = 0 THEN 'VIP50' ELSE '' END AS coupon_code,
  1500 + MOD(lvl * 7919, 85000) AS total_cents,
  CASE
    WHEN lvl = 15 THEN
      JSON_OBJECT(
        'channel' VALUE 'enterprise_api',
        'items' VALUE JSON_ARRAY(RETURNING JSON)
        RETURNING JSON
      )
    ELSE
      JSON_OBJECT(
        'channel' VALUE CASE WHEN MOD(lvl, 4) = 0 THEN 'enterprise_api' ELSE 'web_portal' END,
        'items' VALUE JSON_ARRAY(
          JSON_OBJECT(
            'sku' VALUE 'SKU-' || LPAD(TO_CHAR(MOD(lvl, 20) + 1), 2, '0'),
            'qty' VALUE MOD(lvl, 3) + 1,
            'unit_cents' VALUE 2500 + MOD(lvl * 131, 5500)
            RETURNING JSON
          ),
          JSON_OBJECT(
            'sku' VALUE 'SKU-ACC-' || LPAD(TO_CHAR(MOD(lvl, 8) + 1), 2, '0'),
            'qty' VALUE 1,
            'unit_cents' VALUE 1600
            RETURNING JSON
          )
          RETURNING JSON
        )
        RETURNING JSON
      )
  END AS payload,
  TIMESTAMP '2026-10-01 00:00:00' + NUMTODSINTERVAL(lvl * 30, 'SECOND') AS created_at
FROM (
  SELECT LEVEL AS lvl FROM dual CONNECT BY LEVEL <= 1200
);

CREATE TABLE api_logs (
  id NUMBER(19) PRIMARY KEY,
  client_id VARCHAR2(32) NOT NULL,
  http_status NUMBER(5) NOT NULL,
  latency_ms NUMBER(10) NOT NULL,
  created_at TIMESTAMP(0) NOT NULL
);

CREATE INDEX idx_api_logs_created ON api_logs (created_at);

-- 故意留空 00:45 ~ 01:00 时间桶用于验证 CONNECT BY 空桶补 0
INSERT INTO api_logs (id, client_id, http_status, latency_ms, created_at)
SELECT
  lvl,
  'cli-' || LPAD(TO_CHAR(MOD(lvl, 75) + 1), 3, '0'),
  CASE WHEN MOD(lvl, 19) = 0 THEN 503 WHEN MOD(lvl, 29) = 0 THEN 500 ELSE 200 END,
  12 + MOD(lvl * 37, 220),
  TIMESTAMP '2026-10-01 00:00:00' + NUMTODSINTERVAL(lvl * 14, 'SECOND')
FROM (
  SELECT LEVEL AS lvl FROM dual CONNECT BY LEVEL <= 500
)
WHERE NOT (
  TIMESTAMP '2026-10-01 00:00:00' + NUMTODSINTERVAL(lvl * 14, 'SECOND') >= TIMESTAMP '2026-10-01 00:45:00'
  AND TIMESTAMP '2026-10-01 00:00:00' + NUMTODSINTERVAL(lvl * 14, 'SECOND') < TIMESTAMP '2026-10-01 01:00:00'
);

CREATE TABLE product_sales (
  sku VARCHAR2(32) PRIMARY KEY,
  category VARCHAR2(64) NOT NULL,
  product_name VARCHAR2(96) NOT NULL,
  revenue_cents NUMBER(19) NOT NULL
);

CREATE INDEX idx_sales_cat_rev ON product_sales (category, revenue_cents DESC, sku ASC);

INSERT INTO product_sales (sku, category, product_name, revenue_cents) VALUES
  ('SKU-ORA-01', '核心高可用组件', 'Active Data Guard 实时备库', 1850000);
INSERT INTO product_sales (sku, category, product_name, revenue_cents) VALUES
  ('SKU-ORA-02', '核心高可用组件', 'RAC 多活共享存储引擎', 1620000);
INSERT INTO product_sales (sku, category, product_name, revenue_cents) VALUES
  ('SKU-ORA-03', '核心高可用组件', 'GoldenGate 异构同步器', 910000);
INSERT INTO product_sales (sku, category, product_name, revenue_cents) VALUES
  ('SKU-AI-01', 'AI 与融合检索', 'AI Vector Search 向量索引', 1420000);
INSERT INTO product_sales (sku, category, product_name, revenue_cents) VALUES
  ('SKU-AI-02', 'AI 与融合检索', 'JSON Relational Duality 视图', 1180000);
INSERT INTO product_sales (sku, category, product_name, revenue_cents) VALUES
  ('SKU-AI-03', 'AI 与融合检索', 'Property Graph 图分析引擎', 640000);

CREATE TABLE category_edges (
  parent_id NUMBER(10) NULL,
  child_id NUMBER(10) NOT NULL,
  child_name VARCHAR2(64) NOT NULL
);

-- 包含真实可达有向环 1 -> 2 -> 4 -> 2
INSERT INTO category_edges (parent_id, child_id, child_name) VALUES (NULL, 1, '集团核心账务');
INSERT INTO category_edges (parent_id, child_id, child_name) VALUES (1, 2, '多币种清算网关');
INSERT INTO category_edges (parent_id, child_id, child_name) VALUES (1, 3, '实时风控引擎');
INSERT INTO category_edges (parent_id, child_id, child_name) VALUES (2, 4, '跨境汇兑路由');
INSERT INTO category_edges (parent_id, child_id, child_name) VALUES (4, 2, '回指清算网关');

CREATE TABLE sensor_readings (
  sensor_id VARCHAR2(32) NOT NULL,
  sample_ts TIMESTAMP(0) NOT NULL,
  reading_c NUMBER(5, 2) NULL,
  PRIMARY KEY (sensor_id, sample_ts)
);

INSERT INTO sensor_readings VALUES ('exadata-rack-1', TIMESTAMP '2026-10-01 08:00:00', 22.10);
INSERT INTO sensor_readings VALUES ('exadata-rack-1', TIMESTAMP '2026-10-01 08:05:00', NULL);
INSERT INTO sensor_readings VALUES ('exadata-rack-1', TIMESTAMP '2026-10-01 08:10:00', NULL);
INSERT INTO sensor_readings VALUES ('exadata-rack-1', TIMESTAMP '2026-10-01 08:15:00', 22.95);
INSERT INTO sensor_readings VALUES ('exadata-rack-1', TIMESTAMP '2026-10-01 08:20:00', NULL);

CREATE TABLE inventory (
  sku VARCHAR2(32) PRIMARY KEY,
  stock NUMBER(10) NOT NULL,
  meta JSON NOT NULL,
  updated_at TIMESTAMP(0) NOT NULL
);

INSERT INTO inventory VALUES (
  'SKU-ORA-01',
  100,
  JSON_OBJECT('warehouse' VALUE 'cn-bj-1', 'last_batch' VALUE 'INIT-00' RETURNING JSON),
  TIMESTAMP '2026-10-01 08:00:00'
);
INSERT INTO inventory VALUES (
  'SKU-ORA-02',
  60,
  JSON_OBJECT('warehouse' VALUE 'cn-bj-1', 'last_batch' VALUE 'INIT-00' RETURNING JSON),
  TIMESTAMP '2026-10-01 08:00:00'
);

COMMIT;
EXEC DBMS_STATS.GATHER_SCHEMA_STATS('SHOP_LAB');
EXIT;
SQL

echo "Oracle AI Database 26ai 种子数据与 CBO 统计信息准备完成。"
