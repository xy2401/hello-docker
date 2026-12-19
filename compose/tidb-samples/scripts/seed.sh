#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
TIDB_HOST="${TIDB_HOST:-tidb}"
TIDB_PORT="${TIDB_PORT:-4000}"
TIDB_DB="${TIDB_DATABASE:-shop_lab}"

echo "等待 TiDB 8.5 就绪（最多 90 秒）……"
for ((i = 0; i < 90; i++)); do
  if mysql -h "$TIDB_HOST" -P "$TIDB_PORT" -uroot --protocol=tcp -Nse "SELECT 1" >/dev/null 2>&1; then
    break
  fi
  if (( i == 89 )); then
    echo "TiDB 8.5 未能在 90 秒内就绪" >&2
    exit 1
  fi
  sleep 1
done

echo "初始化 TiDB 8.5 shop_lab 确定性种子数据与多值索引……"
mysql -h "$TIDB_HOST" -P "$TIDB_PORT" -uroot --protocol=tcp --default-character-set=utf8mb4 <<SQL
CREATE DATABASE IF NOT EXISTS \`${TIDB_DB}\` CHARACTER SET utf8mb4 COLLATE utf8mb4_bin;
USE \`${TIDB_DB}\`;
SET NAMES utf8mb4;
SET time_zone = '+00:00';
SET cte_max_recursion_depth = 5000;

DROP TABLE IF EXISTS orders;
DROP TABLE IF EXISTS customers;
DROP TABLE IF EXISTS api_logs;
DROP TABLE IF EXISTS category_edges;
DROP TABLE IF EXISTS product_sales;
DROP TABLE IF EXISTS api_quotas;

CREATE TABLE customers (
  id BIGINT PRIMARY KEY,
  name VARCHAR(64) NOT NULL,
  tier VARCHAR(16) NOT NULL
);

INSERT INTO customers (id, name, tier)
WITH RECURSIVE seq AS (
  SELECT 1 AS g
  UNION ALL
  SELECT g + 1 FROM seq WHERE g < 60
)
SELECT
  g,
  CONCAT('Customer-', LPAD(g, 3, '0')),
  CASE
    WHEN g IN (1, 2, 3, 4) THEN 'VIP'
    WHEN g % 5 = 0 THEN 'PLUS'
    ELSE 'STANDARD'
  END
FROM seq;

CREATE TABLE orders (
  id BIGINT PRIMARY KEY,
  customer_id BIGINT NOT NULL,
  status VARCHAR(16) NOT NULL,
  coupon_code VARCHAR(32) NULL,
  total_cents INT NOT NULL,
  shipped_at DATETIME NULL,
  tags JSON NOT NULL,
  meta JSON NOT NULL,
  created_at DATETIME NOT NULL,
  INDEX idx_orders_cursor (status, created_at DESC, id DESC),
  INDEX idx_orders_customer_total (customer_id, status, total_cents DESC, id DESC),
  INDEX idx_orders_tags_mv ((CAST(tags->'$' AS CHAR(32) ARRAY)))
);

-- Customer 4 不分配订单以验证左连接保留无订单 VIP 客户
INSERT INTO orders (id, customer_id, status, coupon_code, total_cents, shipped_at, tags, meta, created_at)
WITH RECURSIVE seq AS (
  SELECT 1 AS g
  UNION ALL
  SELECT g + 1 FROM seq WHERE g < 1200
)
SELECT
  g AS id,
  CASE WHEN (g % 59) + 1 = 4 THEN 1 ELSE (g % 59) + 1 END AS customer_id,
  CASE WHEN g % 7 = 0 THEN 'CANCELLED' WHEN g % 11 = 0 THEN 'PENDING' ELSE 'PAID' END AS status,
  CASE WHEN g % 3 = 0 THEN 'AUTUMN10' WHEN g % 8 = 0 THEN 'VIP50' ELSE NULL END AS coupon_code,
  1500 + ((g * 7919) % 85000) AS total_cents,
  CASE
    WHEN g % 3 = 0 THEN NULL
    ELSE TIMESTAMPADD(SECOND, g * 45 + 600, TIMESTAMP('2026-10-01 00:00:00'))
  END AS shipped_at,
  CASE
    WHEN g % 80 = 0 THEN JSON_ARRAY('flash_sale', 'featured')
    WHEN g % 5 = 0 THEN JSON_ARRAY('member_day')
    ELSE JSON_ARRAY('regular')
  END AS tags,
  JSON_OBJECT(
    'channel', CASE WHEN g % 4 = 0 THEN 'enterprise_api' ELSE 'web_checkout' END,
    'region', CASE WHEN g % 2 = 0 THEN 'cn-east' ELSE 'cn-north' END
  ) AS meta,
  TIMESTAMPADD(SECOND, g * 30, TIMESTAMP('2026-10-01 00:00:00')) AS created_at
FROM seq;

CREATE TABLE api_logs (
  id BIGINT PRIMARY KEY,
  client_id VARCHAR(32) NOT NULL,
  http_status INT NOT NULL,
  latency_ms INT NOT NULL,
  created_at DATETIME NOT NULL,
  INDEX idx_api_logs_created (created_at)
);

-- 故意留空 00:45 ~ 01:00 时间桶用于验证空桶补 0
INSERT INTO api_logs (id, client_id, http_status, latency_ms, created_at)
WITH RECURSIVE seq AS (
  SELECT 1 AS g
  UNION ALL
  SELECT g + 1 FROM seq WHERE g < 500
)
SELECT
  g,
  CONCAT('cli-', LPAD((g % 75) + 1, 3, '0')),
  CASE WHEN g % 19 = 0 THEN 503 WHEN g % 29 = 0 THEN 500 ELSE 200 END,
  12 + ((g * 37) % 220),
  TIMESTAMPADD(SECOND, g * 14, TIMESTAMP('2026-10-01 00:00:00'))
FROM seq
WHERE NOT (
  TIMESTAMPADD(SECOND, g * 14, TIMESTAMP('2026-10-01 00:00:00')) >= '2026-10-01 00:45:00'
  AND TIMESTAMPADD(SECOND, g * 14, TIMESTAMP('2026-10-01 00:00:00')) < '2026-10-01 01:00:00'
);

CREATE TABLE category_edges (
  parent_id INT NOT NULL,
  child_id INT NOT NULL,
  child_name VARCHAR(64) NOT NULL,
  PRIMARY KEY (parent_id, child_id)
);

INSERT INTO category_edges (parent_id, child_id, child_name) VALUES
  (1, 2, 'TiDB SQL 计算层'),
  (1, 3, 'PD 调度与 TSO 授时层'),
  (2, 4, 'TiKV Raft 存储层'),
  (4, 2, '回指计算层（测试环边）'),
  (2, 5, 'TiFlash MPP 列存层');

CREATE TABLE product_sales (
  sku VARCHAR(32) PRIMARY KEY,
  category VARCHAR(32) NOT NULL,
  product_name VARCHAR(64) NOT NULL,
  revenue_cents BIGINT NOT NULL,
  INDEX idx_sales_cat_rev (category, revenue_cents DESC, sku ASC)
);

INSERT INTO product_sales (sku, category, product_name, revenue_cents) VALUES
  ('SKU-TIDB-01', '分布式存储', 'TiKV 多副本存储引擎', 1420000),
  ('SKU-TIDB-02', '分布式存储', 'TiFlash 实时列存引擎', 1180000),
  ('SKU-TIDB-03', '分布式存储', 'BR 分布式快照备份组件', 620000),
  ('SKU-CDC-01', '数据生态流转', 'TiCDC 增量日志同步器', 980000),
  ('SKU-CDC-02', '数据生态流转', 'DM 数据迁移聚合网关', 760000),
  ('SKU-CDC-03', '数据生态流转', 'Lightning 高速物理导入器', 440000);

CREATE TABLE api_quotas (
  app_id VARCHAR(32) PRIMARY KEY,
  daily_limit INT NOT NULL,
  used_calls INT NOT NULL,
  updated_at DATETIME NOT NULL
);

INSERT INTO api_quotas (app_id, daily_limit, used_calls, updated_at) VALUES
  ('app-checkout', 50000, 1400, '2026-10-01 09:00:00'),
  ('app-analytics', 20000, 350, '2026-10-01 09:00:00');

ANALYZE TABLE customers, orders, api_logs, category_edges, product_sales, api_quotas;
SQL

echo "TiDB 8.5 种子数据与统计信息准备完成。"
