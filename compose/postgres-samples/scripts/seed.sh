#!/usr/bin/env sh
set -eu

cd "$(dirname "$0")/.."

export PGPASSWORD="${POSTGRES_PASSWORD:-example}"
PGUSER="${POSTGRES_USER:-postgres}"
PGDB="${POSTGRES_DB:-shop_lab}"

echo "等待 PostgreSQL 就绪（最多 60 秒）……"
i=0
while [ "$i" -lt 60 ]; do
  if psql -h 127.0.0.1 -U "$PGUSER" -d "$PGDB" -Atqc "SELECT 1" >/dev/null 2>&1; then
    break
  fi
  i=$((i + 1))
  if [ "$i" -eq 60 ]; then
    echo "PostgreSQL 未能在 60 秒内就绪" >&2
    exit 1
  fi
  sleep 1
done

echo "初始化 shop_lab 确定性种子数据与索引……"
psql -h 127.0.0.1 -U "$PGUSER" -d "$PGDB" -v ON_ERROR_STOP=1 <<'SQL'
SET TIME ZONE 'UTC';

DROP TABLE IF EXISTS orders CASCADE;
DROP TABLE IF EXISTS customers CASCADE;
DROP TABLE IF EXISTS api_logs CASCADE;
DROP TABLE IF EXISTS categories CASCADE;
DROP TABLE IF EXISTS service_heartbeats CASCADE;
DROP TABLE IF EXISTS inventory CASCADE;

CREATE TABLE customers (
  id BIGINT PRIMARY KEY,
  name TEXT NOT NULL,
  tier TEXT NOT NULL
);

INSERT INTO customers (id, name, tier)
SELECT
  g,
  'Customer-' || lpad(g::text, 3, '0'),
  CASE
    WHEN g IN (1, 2, 3, 4) THEN 'VIP'
    WHEN g % 5 = 0 THEN 'PLUS'
    ELSE 'STANDARD'
  END
FROM generate_series(1, 60) AS g;

CREATE TABLE orders (
  id BIGINT PRIMARY KEY,
  customer_id BIGINT NOT NULL REFERENCES customers(id),
  status TEXT NOT NULL,
  coupon_code TEXT,
  total_cents INT NOT NULL,
  payload JSONB NOT NULL,
  created_at TIMESTAMPTZ NOT NULL
);

-- Customer 4 故意不生成订单，用于验证 LEFT JOIN LATERAL 保留空父行
INSERT INTO orders (id, customer_id, status, coupon_code, total_cents, payload, created_at)
SELECT
  g AS id,
  CASE WHEN (g % 59) + 1 = 4 THEN 1 ELSE (g % 59) + 1 END AS customer_id,
  CASE WHEN g % 7 = 0 THEN 'CANCELLED' WHEN g % 11 = 0 THEN 'PENDING' ELSE 'PAID' END AS status,
  CASE WHEN g % 3 = 0 THEN 'AUTUMN10' WHEN g % 8 = 0 THEN 'VIP50' ELSE NULL END AS coupon_code,
  1200 + ((g * 7919) % 85000) AS total_cents,
  jsonb_build_object(
    'channel', CASE WHEN g % 2 = 0 THEN 'app' ELSE 'web' END,
    'items', jsonb_build_array(
      jsonb_build_object(
        'sku', 'SKU-' || lpad(((g % 25) + 1)::text, 2, '0'),
        'qty', CASE WHEN g % 97 = 0 THEN 4 ELSE (g % 2) + 1 END,
        'unit_cents', CASE WHEN g % 97 = 0 THEN 2800 ELSE 6500 + ((g * 131) % 9000) END
      ),
      jsonb_build_object(
        'sku', 'SKU-ACC-' || lpad(((g % 10) + 1)::text, 2, '0'),
        'qty', 1,
        'unit_cents', 1500
      )
    )
  ) AS payload,
  TIMESTAMPTZ '2026-10-01 00:00:00+00' + (g * INTERVAL '30 seconds') AS created_at
FROM generate_series(1, 1200) AS g;

CREATE INDEX idx_orders_cursor ON orders (status, created_at DESC, id DESC);
CREATE INDEX idx_orders_customer_total ON orders (customer_id, status, total_cents DESC, id DESC);
CREATE INDEX idx_orders_payload_gin ON orders USING GIN (payload jsonb_path_ops);

CREATE TABLE api_logs (
  id BIGINT PRIMARY KEY,
  endpoint TEXT NOT NULL,
  http_status INT NOT NULL,
  latency_ms INT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL
);

-- 故意跳过 00:45 ~ 01:00 窗口，用于验证 date_bin + generate_series 空桶补 0
INSERT INTO api_logs (id, endpoint, http_status, latency_ms, created_at)
SELECT
  g,
  CASE WHEN g % 3 = 0 THEN '/api/orders' ELSE '/api/catalog' END,
  CASE WHEN g % 19 = 0 THEN 503 WHEN g % 29 = 0 THEN 500 ELSE 200 END,
  12 + ((g * 37) % 240),
  ts
FROM (
  SELECT
    g,
    TIMESTAMPTZ '2026-10-01 00:00:00+00' + (g * INTERVAL '14 seconds') AS ts
  FROM generate_series(1, 500) AS g
) AS raw
WHERE NOT (ts >= TIMESTAMPTZ '2026-10-01 00:45:00+00' AND ts < TIMESTAMPTZ '2026-10-01 01:00:00+00');

CREATE INDEX idx_api_logs_created_at ON api_logs (created_at);

CREATE TABLE categories (
  id INT PRIMARY KEY,
  parent_id INT,
  name TEXT NOT NULL
);

-- 包含正常树 (1 -> 2 -> 4, 1 -> 3) 与一组脏环节点 (10 <-> 11，且 2 -> 10) 用于验证 CYCLE 防环
INSERT INTO categories (id, parent_id, name) VALUES
  (1, NULL, '数据库系统'),
  (2, 1, '关系型数据库'),
  (3, 1, '列式与时序'),
  (4, 2, 'PostgreSQL'),
  (10, 2, '交叉引用专题 A'),
  (11, 10, '交叉引用专题 B');
UPDATE categories SET parent_id = 11 WHERE id = 10;

CREATE TABLE service_heartbeats (
  id BIGINT PRIMARY KEY,
  service TEXT NOT NULL,
  instance_id TEXT NOT NULL,
  cpu_pct NUMERIC(4, 1) NOT NULL,
  mem_mb INT NOT NULL,
  reported_at TIMESTAMPTZ NOT NULL
);

INSERT INTO service_heartbeats (id, service, instance_id, cpu_pct, mem_mb, reported_at)
SELECT
  g,
  (ARRAY['auth-svc', 'billing-svc', 'order-svc', 'search-svc'])[(g % 4) + 1],
  'pod-' || ((g % 4) + 1) || '-' || ((g % 3) + 1),
  round((18.5 + ((g * 17) % 650) / 10.0)::numeric, 1),
  256 + ((g * 29) % 512),
  TIMESTAMPTZ '2026-10-01 06:00:00+00' + (g * INTERVAL '20 seconds')
FROM generate_series(1, 240) AS g;

CREATE INDEX idx_heartbeats_service_ts ON service_heartbeats (service ASC, reported_at DESC, id DESC);

CREATE TABLE inventory (
  sku TEXT PRIMARY KEY,
  warehouse TEXT NOT NULL,
  stock INT NOT NULL,
  updated_at TIMESTAMPTZ NOT NULL
);

INSERT INTO inventory (sku, warehouse, stock, updated_at) VALUES
  ('SKU-KB-01', 'CN-EAST', 100, TIMESTAMPTZ '2026-10-01 08:00:00+00'),
  ('SKU-MS-02', 'CN-EAST', 65,  TIMESTAMPTZ '2026-10-01 08:00:00+00'),
  ('SKU-MN-03', 'CN-SOUTH', 30, TIMESTAMPTZ '2026-10-01 08:00:00+00');

ANALYZE;
SQL

echo "PostgreSQL 种子数据与统计信息准备完成。"
