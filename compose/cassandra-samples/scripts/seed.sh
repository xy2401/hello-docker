#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
CQLSH=(/opt/cassandra/bin/cqlsh 127.0.0.1 9042)

echo "等待 Apache Cassandra 5.0 就绪（最多 120 秒）……"
for ((i = 0; i < 120; i++)); do
  if "${CQLSH[@]}" -e "SELECT release_version FROM system.local;" >/dev/null 2>&1; then
    break
  fi
  if (( i == 119 )); then
    echo "Apache Cassandra 5.0 未能在 120 秒内就绪" >&2
    exit 1
  fi
  sleep 1
done

echo "初始化 Cassandra 5.0 shop_lab 宽列分区表、SAI 索引、COUNTER 表与确定性种子数据……"
"${CQLSH[@]}" <<'CQL'
DROP KEYSPACE IF EXISTS shop_lab;

CREATE KEYSPACE shop_lab
WITH replication = {'class': 'SimpleStrategy', 'replication_factor': 1};

USE shop_lab;

CREATE TABLE orders_by_tenant (
  tenant_id text,
  created_at timestamp,
  order_id text,
  customer_id text,
  status text,
  amount int,
  tags set<text>,
  PRIMARY KEY ((tenant_id), created_at, order_id)
) WITH CLUSTERING ORDER BY (created_at DESC, order_id DESC);

CREATE CUSTOM INDEX idx_orders_status_sai ON orders_by_tenant (status) USING 'sai';
CREATE CUSTOM INDEX idx_orders_tags_sai ON orders_by_tenant (tags) USING 'sai';

INSERT INTO orders_by_tenant (tenant_id, created_at, order_id, customer_id, status, amount, tags)
VALUES ('cn-east', '2026-10-01 00:05:00+0000', 'ORD-0001', 'CUST-01', 'PAID', 520, {'vip', 'annual'});
INSERT INTO orders_by_tenant (tenant_id, created_at, order_id, customer_id, status, amount, tags)
VALUES ('cn-east', '2026-10-01 00:18:00+0000', 'ORD-0003', 'CUST-03', 'FAILED', 150, {'trial'});
INSERT INTO orders_by_tenant (tenant_id, created_at, order_id, customer_id, status, amount, tags)
VALUES ('cn-east', '2026-10-01 00:22:00+0000', 'ORD-0004', 'CUST-04', 'PAID', 390, {'vip'});
INSERT INTO orders_by_tenant (tenant_id, created_at, order_id, customer_id, status, amount, tags)
VALUES ('cn-east', '2026-10-01 00:28:00+0000', 'ORD-0005', 'CUST-01', 'PAID', 310, {'annual'});
INSERT INTO orders_by_tenant (tenant_id, created_at, order_id, customer_id, status, amount, tags)
VALUES ('cn-east', '2026-10-01 00:48:00+0000', 'ORD-0008', 'CUST-03', 'PAID', 260, {'standard'});
INSERT INTO orders_by_tenant (tenant_id, created_at, order_id, customer_id, status, amount, tags)
VALUES ('cn-east', '2026-10-01 00:50:00+0000', 'ORD-0009', 'CUST-01', 'PAID', 760, {'vip', 'annual'});
INSERT INTO orders_by_tenant (tenant_id, created_at, order_id, customer_id, status, amount, tags)
VALUES ('cn-east', '2026-10-01 01:05:00+0000', 'ORD-0010', 'CUST-02', 'PAID', 1080, {'vip', 'annual'});
INSERT INTO orders_by_tenant (tenant_id, created_at, order_id, customer_id, status, amount, tags)
VALUES ('cn-south', '2026-10-01 00:31:00+0000', 'ORD-0006', 'CUST-02', 'PAID', 860, {'vip', 'annual'});

CREATE TABLE telemetry_by_device_day (
  device_id text,
  day_bucket text,
  ts timestamp,
  cpu_pct double,
  mem_mb int,
  PRIMARY KEY ((device_id, day_bucket), ts)
) WITH CLUSTERING ORDER BY (ts ASC);

INSERT INTO telemetry_by_device_day (device_id, day_bucket, ts, cpu_pct, mem_mb) VALUES ('edge-gw-01', '2026-10-01', '2026-10-01 00:05:00+0000', 41.2, 1820);
INSERT INTO telemetry_by_device_day (device_id, day_bucket, ts, cpu_pct, mem_mb) VALUES ('edge-gw-01', '2026-10-01', '2026-10-01 00:20:00+0000', 46.8, 1940);
INSERT INTO telemetry_by_device_day (device_id, day_bucket, ts, cpu_pct, mem_mb) VALUES ('edge-gw-01', '2026-10-01', '2026-10-01 00:35:00+0000', 52.5, 2110);
INSERT INTO telemetry_by_device_day (device_id, day_bucket, ts, cpu_pct, mem_mb) VALUES ('edge-gw-01', '2026-10-01', '2026-10-01 01:05:00+0000', 48.0, 2030);
INSERT INTO telemetry_by_device_day (device_id, day_bucket, ts, cpu_pct, mem_mb) VALUES ('edge-gw-01', '2026-10-01', '2026-10-01 01:25:00+0000', 44.1, 1980);

CREATE TABLE metrics_by_region_bucket (
  region text,
  bucket_15m timestamp,
  host text,
  req_count int,
  p99_ms int,
  PRIMARY KEY ((region), bucket_15m, host)
) WITH CLUSTERING ORDER BY (bucket_15m ASC, host ASC);

INSERT INTO metrics_by_region_bucket (region, bucket_15m, host, req_count, p99_ms) VALUES ('cn-east', '2026-10-01 00:00:00+0000', 'edge-gw-01', 260, 48);
INSERT INTO metrics_by_region_bucket (region, bucket_15m, host, req_count, p99_ms) VALUES ('cn-east', '2026-10-01 00:00:00+0000', 'edge-gw-02', 195, 42);
INSERT INTO metrics_by_region_bucket (region, bucket_15m, host, req_count, p99_ms) VALUES ('cn-east', '2026-10-01 00:15:00+0000', 'edge-gw-01', 310, 61);
INSERT INTO metrics_by_region_bucket (region, bucket_15m, host, req_count, p99_ms) VALUES ('cn-east', '2026-10-01 00:15:00+0000', 'edge-gw-02', 220, 55);
INSERT INTO metrics_by_region_bucket (region, bucket_15m, host, req_count, p99_ms) VALUES ('cn-east', '2026-10-01 00:30:00+0000', 'edge-gw-01', 340, 74);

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

INSERT INTO top_products_by_category (category, revenue, sku, title) VALUES ('database', 19200, 'SKU-CASS-SAI', 'Storage-Attached Index Engine');
INSERT INTO top_products_by_category (category, revenue, sku, title) VALUES ('database', 15800, 'SKU-PAXOS-KV', 'Linearizable LWT Consensus');
INSERT INTO top_products_by_category (category, revenue, sku, title) VALUES ('database', 9400, 'SKU-SST-TOOL', 'SSTable Compaction Inspector');
INSERT INTO top_products_by_category (category, revenue, sku, title) VALUES ('observability', 13400, 'SKU-TRACE-AGENT', 'Coordinator Trace Collector');
INSERT INTO top_products_by_category (category, revenue, sku, title) VALUES ('observability', 9100, 'SKU-METRIC-EXPORTER', 'JMX Prometheus Exporter');
INSERT INTO top_products_by_category (category, revenue, sku, title) VALUES ('security', 16100, 'SKU-MTLS-MESH', 'Internode mTLS Guard');
INSERT INTO top_products_by_category (category, revenue, sku, title) VALUES ('security', 11500, 'SKU-AUDIT-LOG', 'CQL Audit Trail Sink');

CREATE TABLE api_gateway_counters (
  tenant_id text,
  route text,
  allowed_calls counter,
  throttled_calls counter,
  PRIMARY KEY ((tenant_id), route)
);

UPDATE api_gateway_counters SET allowed_calls = allowed_calls + 1420, throttled_calls = throttled_calls + 12 WHERE tenant_id = 'cn-east' AND route = '/api/v2/orders';
UPDATE api_gateway_counters SET allowed_calls = allowed_calls + 890, throttled_calls = throttled_calls + 3 WHERE tenant_id = 'cn-east' AND route = '/api/v2/payments';

CREATE TABLE payment_idempotency (
  idempotency_key text PRIMARY KEY,
  order_id text,
  status text,
  amount int
);

INSERT INTO payment_idempotency (idempotency_key, order_id, status, amount)
VALUES ('IDEM-EVT-9001', 'ORD-0001', 'PAID', 520);
CQL

# 刷盘确保 SSTable 与 SAI 索引段落盘以便 TRACING 观察真实 SSTable / SAI 读取轨迹
/opt/cassandra/bin/nodetool flush shop_lab >/dev/null 2>&1 || true

echo "Apache Cassandra 5.0 种子数据与 SAI 索引准备完成。"
