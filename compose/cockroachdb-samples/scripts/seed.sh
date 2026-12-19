#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
CRDB_SQL=(cockroach sql --insecure --host=127.0.0.1:26257)

echo "等待 CockroachDB 25.2 就绪（最多 90 秒）……"
for ((i = 0; i < 90; i++)); do
  if "${CRDB_SQL[@]}" --execute="SELECT 1;" >/dev/null 2>&1; then
    break
  fi
  if (( i == 89 )); then
    echo "CockroachDB 25.2 未能在 90 秒内就绪" >&2
    exit 1
  fi
  sleep 1
done

echo "初始化 CockroachDB 25.2 shop_lab 确定性种子数据与 STORING / INVERTED 索引……"
"${CRDB_SQL[@]}" <<'SQL'
CREATE DATABASE IF NOT EXISTS shop_lab;
USE shop_lab;
SET TIME ZONE 'UTC';

DROP TABLE IF EXISTS orders CASCADE;
DROP TABLE IF EXISTS customers CASCADE;
DROP TABLE IF EXISTS api_logs CASCADE;
DROP TABLE IF EXISTS category_edges CASCADE;
DROP TABLE IF EXISTS product_sales CASCADE;
DROP TABLE IF EXISTS api_quotas CASCADE;

CREATE TABLE customers (
  id INT8 PRIMARY KEY,
  name STRING NOT NULL,
  tier STRING NOT NULL
);

INSERT INTO customers (id, name, tier)
SELECT
  g,
  'Customer-' || lpad(g::STRING, 3, '0'),
  CASE
    WHEN g IN (1, 2, 3, 4) THEN 'VIP'
    WHEN g % 5 = 0 THEN 'PLUS'
    ELSE 'STANDARD'
  END
FROM generate_series(1, 60) AS t(g);

CREATE TABLE orders (
  id INT8 PRIMARY KEY,
  customer_id INT8 NOT NULL REFERENCES customers(id),
  status STRING NOT NULL,
  coupon_code STRING NULL,
  total_cents INT8 NOT NULL,
  shipped_at TIMESTAMPTZ NULL,
  payload JSONB NOT NULL,
  created_at TIMESTAMPTZ NOT NULL,
  INDEX idx_orders_cursor (status ASC, created_at DESC, id DESC)
    STORING (customer_id, coupon_code, total_cents),
  INDEX idx_orders_customer_total (customer_id ASC, status ASC, total_cents DESC, id DESC),
  INVERTED INDEX idx_orders_payload_inv (payload)
);

-- Customer 4 不分配订单以验证 LEFT JOIN LATERAL 保留空父行
INSERT INTO orders (id, customer_id, status, coupon_code, total_cents, shipped_at, payload, created_at)
SELECT
  g AS id,
  CASE WHEN (g % 59) + 1 = 4 THEN 1 ELSE (g % 59) + 1 END AS customer_id,
  CASE WHEN g % 7 = 0 THEN 'CANCELLED' WHEN g % 11 = 0 THEN 'PENDING' ELSE 'PAID' END AS status,
  CASE WHEN g % 3 = 0 THEN 'AUTUMN10' WHEN g % 8 = 0 THEN 'VIP50' ELSE NULL END AS coupon_code,
  1500 + ((g * 7919) % 85000) AS total_cents,
  CASE
    WHEN g % 3 = 0 THEN NULL
    ELSE '2026-10-01 00:10:00+00'::TIMESTAMPTZ + (g * 45) * INTERVAL '1 second'
  END AS shipped_at,
  jsonb_build_object(
    'channel', CASE WHEN g % 4 = 0 THEN 'enterprise_api' ELSE 'web_checkout' END,
    'tags', CASE
      WHEN g % 80 = 0 THEN '["flash_sale", "featured"]'::JSONB
      WHEN g % 5 = 0 THEN '["member_day"]'::JSONB
      ELSE '["regular"]'::JSONB
    END
  ) AS payload,
  '2026-10-01 00:00:00+00'::TIMESTAMPTZ + (g * 30) * INTERVAL '1 second' AS created_at
FROM generate_series(1, 1200) AS t(g);

CREATE TABLE api_logs (
  id INT8 PRIMARY KEY,
  client_id STRING NOT NULL,
  http_status INT8 NOT NULL,
  latency_ms INT8 NOT NULL,
  created_at TIMESTAMPTZ NOT NULL,
  INDEX idx_api_logs_created (created_at)
);

-- 故意留空 00:45 ~ 01:00 时间桶用于验证空桶补 0
INSERT INTO api_logs (id, client_id, http_status, latency_ms, created_at)
SELECT
  g,
  'cli-' || lpad(((g % 75) + 1)::STRING, 3, '0'),
  CASE WHEN g % 19 = 0 THEN 503 WHEN g % 29 = 0 THEN 500 ELSE 200 END,
  12 + ((g * 37) % 220),
  '2026-10-01 00:00:00+00'::TIMESTAMPTZ + (g * 14) * INTERVAL '1 second'
FROM generate_series(1, 500) AS t(g)
WHERE NOT (
  '2026-10-01 00:00:00+00'::TIMESTAMPTZ + (g * 14) * INTERVAL '1 second' >= '2026-10-01 00:45:00+00'
  AND '2026-10-01 00:00:00+00'::TIMESTAMPTZ + (g * 14) * INTERVAL '1 second' < '2026-10-01 01:00:00+00'
);

CREATE TABLE category_edges (
  parent_id INT8 NOT NULL,
  child_id INT8 NOT NULL,
  child_name STRING NOT NULL,
  PRIMARY KEY (parent_id, child_id)
);

INSERT INTO category_edges VALUES
  (1, 2, 'SQL 优化与分片协调层'),
  (1, 3, 'HLC 混合逻辑时钟层'),
  (2, 4, 'Multi-Raft Range 复制层'),
  (4, 2, '回指协调层（测试环边）'),
  (4, 5, 'Pebble LSM 存储层');

CREATE TABLE product_sales (
  sku STRING PRIMARY KEY,
  category STRING NOT NULL,
  product_name STRING NOT NULL,
  revenue_cents INT8 NOT NULL,
  INDEX idx_sales_cat_rev (category ASC, revenue_cents DESC, sku ASC)
);

INSERT INTO product_sales VALUES
  ('SKU-CRDB-01', '多活容灾组件', 'Regional by Row 行级地域归属', 1580000),
  ('SKU-CRDB-02', '多活容灾组件', 'Follower Reads 就近历史读', 1240000),
  ('SKU-CRDB-03', '多活容灾组件', 'Survival Goal 跨可用区容灾', 790000),
  ('SKU-CDC-11', '数据流集成', 'Changefeed Kafka 实时订阅', 1120000),
  ('SKU-CDC-12', '数据流集成', '分布式增量云备份套件', 870000),
  ('SKU-CDC-13', '数据流集成', 'IMPORT INTO 并行装载器', 530000);

CREATE TABLE api_quotas (
  app_id STRING PRIMARY KEY,
  daily_limit INT8 NOT NULL,
  used_calls INT8 NOT NULL,
  updated_at TIMESTAMPTZ NOT NULL
);

INSERT INTO api_quotas VALUES
  ('app-checkout', 50000, 1400, '2026-10-01 09:00:00+00'),
  ('app-analytics', 20000, 350, '2026-10-01 09:00:00+00');

ANALYZE customers;
ANALYZE orders;
ANALYZE api_logs;
ANALYZE category_edges;
ANALYZE product_sales;
ANALYZE api_quotas;
SQL

# 等待 2 秒以确保 AS OF SYSTEM TIME '-1s' 位于建表提交时间戳之后
sleep 2
echo "CockroachDB 25.2 种子数据准备完成。"
