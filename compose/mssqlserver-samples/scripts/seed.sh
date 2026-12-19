#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

SA_PWD="${MSSQL_SA_PASSWORD:-Hello_sql_2026!}"
if [[ -x /opt/mssql-tools18/bin/sqlcmd ]]; then
  SQLCMD=(/opt/mssql-tools18/bin/sqlcmd -S 127.0.0.1 -U sa -P "$SA_PWD" -C -I -b)
else
  SQLCMD=(/opt/mssql-tools/bin/sqlcmd -S 127.0.0.1 -U sa -P "$SA_PWD" -I -b)
fi

echo "等待 SQL Server 2022 就绪（最多 90 秒）……"
for ((i = 0; i < 90; i++)); do
  if "${SQLCMD[@]}" -Q "SELECT 1" >/dev/null 2>&1; then
    break
  fi
  if (( i == 89 )); then
    echo "SQL Server 2022 未能在 90 秒内就绪" >&2
    exit 1
  fi
  sleep 1
done

echo "初始化 SQL Server 2022 shop_lab 确定性种子数据与索引……"
"${SQLCMD[@]}" <<'SQL'
SET NOCOUNT ON;
IF DB_ID(N'shop_lab') IS NULL
BEGIN
  CREATE DATABASE shop_lab;
END
GO

ALTER DATABASE shop_lab SET COMPATIBILITY_LEVEL = 160;
GO

USE shop_lab;
GO

SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;

DROP TABLE IF EXISTS dbo.orders;
DROP TABLE IF EXISTS dbo.customers;
DROP TABLE IF EXISTS dbo.api_logs;
DROP TABLE IF EXISTS dbo.category_edges;
DROP TABLE IF EXISTS dbo.sensor_readings;
DROP TABLE IF EXISTS dbo.product_sales;
DROP TABLE IF EXISTS dbo.inventory;
GO

CREATE TABLE dbo.customers (
  id BIGINT NOT NULL PRIMARY KEY,
  name NVARCHAR(64) NOT NULL,
  tier VARCHAR(16) NOT NULL
);

INSERT INTO dbo.customers (id, name, tier)
SELECT
  value,
  CONCAT(N'Customer-', FORMAT(value, '000')),
  CASE
    WHEN value IN (1, 2, 3, 4) THEN 'VIP'
    WHEN value % 5 = 0 THEN 'PLUS'
    ELSE 'STANDARD'
  END
FROM GENERATE_SERIES(1, 60, 1);

CREATE TABLE dbo.orders (
  id BIGINT NOT NULL PRIMARY KEY,
  customer_id BIGINT NOT NULL,
  status VARCHAR(16) NOT NULL,
  coupon_code VARCHAR(32) NULL,
  total_cents INT NOT NULL,
  payload NVARCHAR(MAX) NOT NULL,
  created_at DATETIME2(0) NOT NULL,
  CONSTRAINT fk_orders_customers FOREIGN KEY (customer_id) REFERENCES dbo.customers(id)
);

CREATE INDEX idx_orders_cursor ON dbo.orders (status ASC, created_at DESC, id DESC)
  INCLUDE (customer_id, coupon_code, total_cents);
CREATE INDEX idx_orders_customer_total ON dbo.orders (customer_id ASC, status ASC, total_cents DESC, id DESC);

-- Customer 4 不分配订单，用于验证 OUTER APPLY 保留空父行
INSERT INTO dbo.orders (id, customer_id, status, coupon_code, total_cents, payload, created_at)
SELECT
  g.value AS id,
  CASE WHEN (g.value % 59) + 1 = 4 THEN 1 ELSE (g.value % 59) + 1 END AS customer_id,
  CASE WHEN g.value % 7 = 0 THEN 'CANCELLED' WHEN g.value % 11 = 0 THEN 'PENDING' ELSE 'PAID' END AS status,
  CASE WHEN g.value % 3 = 0 THEN 'AUTUMN10' WHEN g.value % 8 = 0 THEN 'VIP50' ELSE NULL END AS coupon_code,
  1600 + ((g.value * 7919) % 82000) AS total_cents,
  CONCAT(
    N'{"channel":"',
    CASE WHEN g.value % 4 = 0 THEN 'enterprise_erp' ELSE 'web_portal' END,
    N'","items":[{"sku":"SKU-',
    FORMAT((g.value % 20) + 1, '00'),
    N'","qty":',
    CASE WHEN g.value % 30 = 0 THEN 5 ELSE (g.value % 3) + 1 END,
    N',"unit_cents":',
    CASE WHEN g.value % 30 = 0 THEN 2400 ELSE 3600 + ((g.value * 97) % 4000) END,
    N'},{"sku":"SKU-ACC-',
    FORMAT((g.value % 8) + 1, '00'),
    N'","qty":1,"unit_cents":1900}]}'
  ) AS payload,
  DATEADD(SECOND, g.value * 30, CAST('2026-10-01T00:00:00' AS DATETIME2(0))) AS created_at
FROM GENERATE_SERIES(1, 1200, 1) AS g;

CREATE TABLE dbo.api_logs (
  id BIGINT NOT NULL PRIMARY KEY,
  client_id VARCHAR(32) NOT NULL,
  http_status INT NOT NULL,
  latency_ms INT NOT NULL,
  created_at DATETIME2(0) NOT NULL,
  INDEX idx_api_logs_created (created_at)
);

-- 故意留空 00:45 ~ 01:00 时间桶用于验证 GENERATE_SERIES + DATE_BUCKET 空桶补 0
INSERT INTO dbo.api_logs (id, client_id, http_status, latency_ms, created_at)
SELECT
  g.value,
  CONCAT('cli-', FORMAT((g.value % 75) + 1, '000')),
  CASE WHEN g.value % 19 = 0 THEN 503 WHEN g.value % 29 = 0 THEN 500 ELSE 200 END,
  14 + ((g.value * 37) % 210),
  DATEADD(SECOND, g.value * 14, CAST('2026-10-01T00:00:00' AS DATETIME2(0)))
FROM GENERATE_SERIES(1, 500, 1) AS g
WHERE NOT (
  DATEADD(SECOND, g.value * 14, CAST('2026-10-01T00:00:00' AS DATETIME2(0))) >= '2026-10-01T00:45:00'
  AND DATEADD(SECOND, g.value * 14, CAST('2026-10-01T00:00:00' AS DATETIME2(0))) < '2026-10-01T01:00:00'
);

CREATE TABLE dbo.category_edges (
  parent_id INT NOT NULL,
  child_id INT NOT NULL,
  child_name NVARCHAR(64) NOT NULL,
  PRIMARY KEY (parent_id, child_id)
);

INSERT INTO dbo.category_edges (parent_id, child_id, child_name) VALUES
  (1, 2, N'订单编排服务'),
  (1, 3, N'清结算账务服务'),
  (2, 4, N'库存预占节点'),
  (4, 2, N'回指订单编排（测试环边）'),
  (3, 5, N'日终对账引擎');

CREATE TABLE dbo.sensor_readings (
  sensor_id VARCHAR(32) NOT NULL,
  sample_ts DATETIME2(0) NOT NULL,
  reading_c DECIMAL(5, 2) NULL,
  PRIMARY KEY (sensor_id, sample_ts)
);

INSERT INTO dbo.sensor_readings (sensor_id, sample_ts, reading_c) VALUES
  ('ups-room-01', '2026-10-01T08:00:00', 21.80),
  ('ups-room-01', '2026-10-01T08:05:00', NULL),
  ('ups-room-01', '2026-10-01T08:10:00', NULL),
  ('ups-room-01', '2026-10-01T08:15:00', 22.60),
  ('ups-room-01', '2026-10-01T08:20:00', NULL);

CREATE TABLE dbo.product_sales (
  sku VARCHAR(32) NOT NULL PRIMARY KEY,
  category NVARCHAR(32) NOT NULL,
  product_name NVARCHAR(64) NOT NULL,
  revenue_cents BIGINT NOT NULL,
  INDEX idx_sales_cat_rev (category ASC, revenue_cents DESC, sku ASC)
);

INSERT INTO dbo.product_sales (sku, category, product_name, revenue_cents) VALUES
  ('SKU-ENT-01', N'核心数据库组件', N'Always On 高可用套件', 1650000),
  ('SKU-ENT-02', N'核心数据库组件', N'Columnstore 列存加速包', 1320000),
  ('SKU-ENT-03', N'核心数据库组件', N'Query Store 诊断模块', 680000),
  ('SKU-SEC-01', N'数据安全治理', N'TDE 透明数据加密网关', 1190000),
  ('SKU-SEC-02', N'数据安全治理', N'Always Encrypted 密钥代理', 940000),
  ('SKU-SEC-03', N'数据安全治理', N'动态数据脱敏审计器', 510000);

CREATE TABLE dbo.inventory (
  sku VARCHAR(32) NOT NULL PRIMARY KEY,
  stock INT NOT NULL,
  updated_at DATETIME2(0) NOT NULL
);

INSERT INTO dbo.inventory (sku, stock, updated_at) VALUES
  ('SKU-ENT-01', 150, '2026-10-01T08:00:00'),
  ('SKU-ENT-02', 90, '2026-10-01T08:00:00');

UPDATE STATISTICS dbo.customers;
UPDATE STATISTICS dbo.orders;
UPDATE STATISTICS dbo.api_logs;
UPDATE STATISTICS dbo.category_edges;
UPDATE STATISTICS dbo.sensor_readings;
UPDATE STATISTICS dbo.product_sales;
UPDATE STATISTICS dbo.inventory;
GO
SQL

echo "SQL Server 2022 种子数据与统计信息准备完成。"
