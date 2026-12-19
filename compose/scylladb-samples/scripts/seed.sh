#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
CQLSH=(cqlsh "$(hostname -i)" 9042)

echo "等待 ScyllaDB 2025.2 就绪（最多 120 秒）……"
for ((i = 0; i < 120; i++)); do
  if "${CQLSH[@]}" -e "SELECT release_version FROM system.local;" >/dev/null 2>&1; then
    break
  fi
  if (( i == 119 )); then
    echo "ScyllaDB 2025.2 未能在 120 秒内就绪" >&2
    exit 1
  fi
  sleep 1
done

echo "初始化 ScyllaDB 2025.2 shop_lab 宽列分区表、本地二级索引与确定性种子数据……"
"${CQLSH[@]}" <<'CQL'
DROP KEYSPACE IF EXISTS shop_lab;

CREATE KEYSPACE shop_lab
WITH replication = {'class': 'NetworkTopologyStrategy', 'replication_factor': 1}
AND tablets = {'enabled': false};

USE shop_lab;

CREATE TABLE orders_by_tenant (
  tenant_id text,
  created_at timestamp,
  order_id text,
  customer_id text,
  status text,
  amount int,
  coupon_code text,
  tags set<text>,
  PRIMARY KEY ((tenant_id), created_at, order_id)
) WITH CLUSTERING ORDER BY (created_at DESC, order_id DESC);

CREATE INDEX idx_orders_local_status ON orders_by_tenant ((tenant_id), status);

INSERT INTO orders_by_tenant (tenant_id, created_at, order_id, customer_id, status, amount, coupon_code, tags)
VALUES ('cn-east', '2026-10-01 00:05:00+0000', 'ORD-0001', 'CUST-01', 'PAID', 520, 'SAVE20', {'vip', 'annual'})
USING TIMESTAMP 1790813100000000;

INSERT INTO orders_by_tenant (tenant_id, created_at, order_id, customer_id, status, amount, coupon_code, tags)
VALUES ('cn-east', '2026-10-01 00:18:00+0000', 'ORD-0003', 'CUST-03', 'FAILED', 150, null, {'trial'})
USING TIMESTAMP 1790813880000000;

INSERT INTO orders_by_tenant (tenant_id, created_at, order_id, customer_id, status, amount, coupon_code, tags)
VALUES ('cn-east', '2026-10-01 00:22:00+0000', 'ORD-0004', 'CUST-04', 'PAID', 390, null, {'vip'})
USING TIMESTAMP 1790814120000000;

INSERT INTO orders_by_tenant (tenant_id, created_at, order_id, customer_id, status, amount, coupon_code, tags)
VALUES ('cn-east', '2026-10-01 00:28:00+0000', 'ORD-0005', 'CUST-01', 'PAID', 310, 'ANNUAL10', {'annual'})
USING TIMESTAMP 1790814480000000;

INSERT INTO orders_by_tenant (tenant_id, created_at, order_id, customer_id, status, amount, coupon_code, tags)
VALUES ('cn-east', '2026-10-01 00:48:00+0000', 'ORD-0008', 'CUST-03', 'PAID', 260, null, {'standard'})
USING TIMESTAMP 1790815680000000;

INSERT INTO orders_by_tenant (tenant_id, created_at, order_id, customer_id, status, amount, coupon_code, tags)
VALUES ('cn-east', '2026-10-01 00:50:00+0000', 'ORD-0009', 'CUST-01', 'PAID', 760, 'SAVE20', {'vip', 'annual'})
USING TIMESTAMP 1790815800000000;

INSERT INTO orders_by_tenant (tenant_id, created_at, order_id, customer_id, status, amount, coupon_code, tags)
VALUES ('cn-east', '2026-10-01 01:05:00+0000', 'ORD-0010', 'CUST-02', 'PAID', 1080, 'VIP100', {'vip', 'annual'})
USING TIMESTAMP 1790816700000000;

CREATE TABLE telemetry_by_device_day (
  device_id text,
  day_bucket text,
  ts timestamp,
  cpu_pct double,
  mem_mb int,
  PRIMARY KEY ((device_id, day_bucket), ts)
) WITH CLUSTERING ORDER BY (ts ASC);

INSERT INTO telemetry_by_device_day (device_id, day_bucket, ts, cpu_pct, mem_mb) VALUES ('edge-gw-01', '2026-10-01', '2026-10-01 00:05:00+0000', 39.4, 1760);
INSERT INTO telemetry_by_device_day (device_id, day_bucket, ts, cpu_pct, mem_mb) VALUES ('edge-gw-01', '2026-10-01', '2026-10-01 00:20:00+0000', 44.2, 1890);
INSERT INTO telemetry_by_device_day (device_id, day_bucket, ts, cpu_pct, mem_mb) VALUES ('edge-gw-01', '2026-10-01', '2026-10-01 00:35:00+0000', 51.0, 2040);
INSERT INTO telemetry_by_device_day (device_id, day_bucket, ts, cpu_pct, mem_mb) VALUES ('edge-gw-01', '2026-10-01', '2026-10-01 01:05:00+0000', 46.5, 1950);

CREATE TABLE metrics_by_region_bucket (
  region text,
  bucket_15m timestamp,
  host text,
  req_count int,
  p99_ms int,
  PRIMARY KEY ((region), bucket_15m, host)
) WITH CLUSTERING ORDER BY (bucket_15m ASC, host ASC);

INSERT INTO metrics_by_region_bucket (region, bucket_15m, host, req_count, p99_ms) VALUES ('cn-east', '2026-10-01 00:00:00+0000', 'edge-gw-01', 280, 32);
INSERT INTO metrics_by_region_bucket (region, bucket_15m, host, req_count, p99_ms) VALUES ('cn-east', '2026-10-01 00:00:00+0000', 'edge-gw-02', 210, 29);
INSERT INTO metrics_by_region_bucket (region, bucket_15m, host, req_count, p99_ms) VALUES ('cn-east', '2026-10-01 00:15:00+0000', 'edge-gw-01', 330, 41);
INSERT INTO metrics_by_region_bucket (region, bucket_15m, host, req_count, p99_ms) VALUES ('cn-east', '2026-10-01 00:15:00+0000', 'edge-gw-02', 240, 38);
INSERT INTO metrics_by_region_bucket (region, bucket_15m, host, req_count, p99_ms) VALUES ('cn-east', '2026-10-01 00:30:00+0000', 'edge-gw-01', 360, 47);

CREATE TABLE customer_order_timeline (
  customer_id text,
  customer_name text STATIC,
  customer_tier text STATIC,
  created_at timestamp,
  order_id text,
  amount int,
  status text,
  PRIMARY KEY ((customer_id), created_at, order_id)
) WITH CLUSTERING ORDER BY (created_at DESC, order_id DESC);

INSERT INTO customer_order_timeline (customer_id, customer_name, customer_tier, created_at, order_id, amount, status)
VALUES ('CUST-01', '林知夏', 'enterprise', '2026-10-01 00:05:00+0000', 'ORD-0001', 520, 'PAID');
INSERT INTO customer_order_timeline (customer_id, created_at, order_id, amount, status)
VALUES ('CUST-01', '2026-10-01 00:28:00+0000', 'ORD-0005', 310, 'PAID');
INSERT INTO customer_order_timeline (customer_id, created_at, order_id, amount, status)
VALUES ('CUST-01', '2026-10-01 00:50:00+0000', 'ORD-0009', 760, 'PAID');
INSERT INTO customer_order_timeline (customer_id, created_at, order_id, amount, status)
VALUES ('CUST-01', '2026-09-30 23:40:00+0000', 'ORD-0000', 190, 'PAID');

CREATE TABLE top_products_by_category (
  category text,
  revenue int,
  sku text,
  title text,
  PRIMARY KEY ((category), revenue, sku)
) WITH CLUSTERING ORDER BY (revenue DESC, sku ASC);

INSERT INTO top_products_by_category (category, revenue, sku, title) VALUES ('database', 21400, 'SKU-SEASTAR-CORE', 'Shard-per-Core C++ Storage Engine');
INSERT INTO top_products_by_category (category, revenue, sku, title) VALUES ('database', 17600, 'SKU-RAFT-TABLETS', 'Raft Schema & Tablet Scheduler');
INSERT INTO top_products_by_category (category, revenue, sku, title) VALUES ('database', 10200, 'SKU-IOTUNE-PRO', 'NVMe Disk I/O Queue Calibrator');
INSERT INTO top_products_by_category (category, revenue, sku, title) VALUES ('observability', 14100, 'SKU-SHARD-TRACER', 'Per-Shard Latency Histogram');
INSERT INTO top_products_by_category (category, revenue, sku, title) VALUES ('observability', 9500, 'SKU-CACHE-AUDITOR', 'Row Cache Hit-Rate Inspector');
INSERT INTO top_products_by_category (category, revenue, sku, title) VALUES ('security', 16800, 'SKU-RBAC-AUTH', 'Salted Challenge Response Auth');
INSERT INTO top_products_by_category (category, revenue, sku, title) VALUES ('security', 11900, 'SKU-KMS-ENCRYPT', 'SSTable At-Rest Encryption');

CREATE TABLE payment_idempotency (
  idempotency_key text PRIMARY KEY,
  order_id text,
  status text,
  amount int
);

INSERT INTO payment_idempotency (idempotency_key, order_id, status, amount)
VALUES ('IDEM-EVT-9001', 'ORD-0001', 'PAID', 520);
CQL

echo "ScyllaDB 2025.2 种子数据与本地二级索引准备完成。"
