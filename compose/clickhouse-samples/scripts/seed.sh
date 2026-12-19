#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
CH_DB="${CLICKHOUSE_DB:-analytics_lab}"

echo "等待 ClickHouse 25.8 就绪（最多 60 秒）……"
for ((i = 0; i < 60; i++)); do
  if clickhouse-client --query "SELECT 1" >/dev/null 2>&1; then
    break
  fi
  if (( i == 59 )); then
    echo "ClickHouse 未能在 60 秒内就绪" >&2
    exit 1
  fi
  sleep 1
done

echo "初始化 ClickHouse analytics_lab 确定性种子数据与稀疏主键……"
clickhouse-client --multiquery <<SQL
CREATE DATABASE IF NOT EXISTS ${CH_DB};

DROP TABLE IF EXISTS ${CH_DB}.span_logs;
DROP TABLE IF EXISTS ${CH_DB}.trades;
DROP TABLE IF EXISTS ${CH_DB}.fx_rates;
DROP TABLE IF EXISTS ${CH_DB}.product_metrics;
DROP TABLE IF EXISTS ${CH_DB}.store_inspections;
DROP TABLE IF EXISTS ${CH_DB}.doc_changelog;

-- 使用 index_granularity = 512 以便在数万行轻量种子集上直观演示 PrimaryKey Granules 颗粒剪枝
CREATE TABLE ${CH_DB}.span_logs (
  service LowCardinality(String),
  ts DateTime('UTC'),
  span_id UInt64,
  user_id UInt64,
  endpoint LowCardinality(String),
  http_status UInt16,
  duration_ms UInt32
)
ENGINE = MergeTree
ORDER BY (service, ts, span_id)
SETTINGS index_granularity = 512;

-- 故意跳过 00:45 ~ 01:00 时段以验证 WITH FILL 空桶补 0
INSERT INTO ${CH_DB}.span_logs
SELECT
  arrayElement(['auth', 'catalog', 'checkout', 'payment'], (number % 4) + 1) AS service,
  toDateTime('2026-10-01 00:00:00', 'UTC') + toIntervalSecond(number * 2) AS ts,
  10000 + number AS span_id,
  1000 + ((number * 37) % 420) AS user_id,
  if(number % 2 = 0, '/v1/charge', '/v1/verify') AS endpoint,
  multiIf(number % 23 = 0, 503, number % 31 = 0, 500, 200) AS http_status,
  15 + ((number * 73) % 480) AS duration_ms
FROM numbers(8000)
WHERE NOT (
  toDateTime('2026-10-01 00:00:00', 'UTC') + toIntervalSecond(number * 2) >= toDateTime('2026-10-01 00:45:00', 'UTC')
  AND toDateTime('2026-10-01 00:00:00', 'UTC') + toIntervalSecond(number * 2) < toDateTime('2026-10-01 01:00:00', 'UTC')
);

OPTIMIZE TABLE ${CH_DB}.span_logs FINAL;

CREATE TABLE ${CH_DB}.fx_rates (
  currency LowCardinality(String),
  quote_ts DateTime('UTC'),
  rate_to_usd Float64
)
ENGINE = MergeTree
ORDER BY (currency, quote_ts);

INSERT INTO ${CH_DB}.fx_rates VALUES
  ('EUR', '2026-10-01 08:00:00', 1.0850),
  ('EUR', '2026-10-01 09:00:00', 1.0890),
  ('EUR', '2026-10-01 10:00:00', 1.0925),
  ('JPY', '2026-10-01 08:00:00', 0.0068),
  ('JPY', '2026-10-01 09:30:00', 0.0069);

CREATE TABLE ${CH_DB}.trades (
  trade_id UInt32,
  currency LowCardinality(String),
  trade_ts DateTime('UTC'),
  amount Float64
)
ENGINE = MergeTree
ORDER BY (currency, trade_ts, trade_id);

INSERT INTO ${CH_DB}.trades VALUES
  (1, 'EUR', '2026-10-01 08:15:00', 1200.00),
  (2, 'EUR', '2026-10-01 09:40:00', 2500.00),
  (3, 'JPY', '2026-10-01 09:10:00', 150000.00),
  (4, 'JPY', '2026-10-01 09:50:00', 200000.00);

CREATE TABLE ${CH_DB}.product_metrics (
  category LowCardinality(String),
  sku String,
  product_name String,
  revenue_cents UInt64
)
ENGINE = MergeTree
ORDER BY (category, sku);

INSERT INTO ${CH_DB}.product_metrics VALUES
  ('计算实例', 'CVM-8C16G', '通用计算型 8 核实例', 1850000),
  ('计算实例', 'CVM-16C32G', '内存增强型 16 核实例', 2420000),
  ('计算实例', 'CVM-4C8G', '轻量入门型 4 核实例', 960000),
  ('云存储', 'COS-STD', '标准对象存储包', 1320000),
  ('云存储', 'CBS-ESSD', '极速型 SSD 云硬盘', 2190000),
  ('云存储', 'COS-ARC', '归档冷存储包', 540000);

CREATE TABLE ${CH_DB}.store_inspections (
  store_id UInt32,
  store_name String,
  city LowCardinality(String),
  grades_grade Array(String),
  grades_score Array(UInt8)
)
ENGINE = MergeTree
ORDER BY store_id;

-- Store 102 虽然同时包含 'A' 和 <=8，但分布在不同索引位置（跨元素），不应被 arrayExists 命中！
INSERT INTO ${CH_DB}.store_inspections VALUES
  (101, '静安中心店', '上海', ['B', 'A'], [14, 6]),
  (102, '徐汇滨江店', '上海', ['A', 'B'], [19, 5]),
  (103, '南山科技店', '深圳', ['A', 'A'], [8, 12]),
  (104, '朝阳公园店', '北京', ['C'], [22]);

CREATE TABLE ${CH_DB}.doc_changelog (
  tenant_id UInt32,
  doc_id String,
  title String,
  status LowCardinality(String),
  ver UInt64,
  is_deleted UInt8
)
ENGINE = ReplacingMergeTree(ver, is_deleted)
ORDER BY (tenant_id, doc_id);

-- 分两次 INSERT 产生多个未合并 Data Parts，验证 argMax 在未触发后台 Merge 时仍能返回最新状态并剔除已删除文档
INSERT INTO ${CH_DB}.doc_changelog VALUES
  (101, 'doc-1', 'ClickHouse 索引设计初稿', 'DRAFT', 1, 0),
  (101, 'doc-2', '临时废弃草稿', 'DRAFT', 1, 0),
  (101, 'doc-3', '列式压缩基准报告', 'PUBLISHED', 1, 0);

INSERT INTO ${CH_DB}.doc_changelog VALUES
  (101, 'doc-1', 'ClickHouse 索引设计终版', 'PUBLISHED', 2, 0),
  (101, 'doc-2', '临时废弃草稿', 'DELETED', 2, 1);
SQL

echo "ClickHouse 25.8 种子数据准备完成。"
