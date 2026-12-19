#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
DB_PATH="/tmp/analytics_lab.duckdb"
DUCKDB_TAG="v2.0.1"
DUCKDB_TAR_SHA256="b676268be4d39e4e41a904442c9796c9914e645cc085c7505f048f2c992b5eca"
DUCKDB_URL="https://github.com/duckdb/duckdb/releases/download/${DUCKDB_TAG}/duckdb-cli-linux-amd64.tar.gz"
CACHED_TAR="data/duckdb-cli-linux-amd64.tar.gz"

if ! command -v duckdb >/dev/null 2>&1; then
  echo "安装锁定的官方 DuckDB ${DUCKDB_TAG} CLI 并核验 SHA-256……"
  if [[ -f "$CACHED_TAR" ]]; then
    cp "$CACHED_TAR" /tmp/duckdb-cli.tar.gz
  else
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -qq
    apt-get install -y -qq --no-install-recommends ca-certificates curl >/dev/null
    curl -fsSL "$DUCKDB_URL" -o /tmp/duckdb-cli.tar.gz
  fi
  echo "${DUCKDB_TAR_SHA256}  /tmp/duckdb-cli.tar.gz" | sha256sum -c -
  tar -xzf /tmp/duckdb-cli.tar.gz -C /usr/local/bin duckdb
  chmod +x /usr/local/bin/duckdb
  rm -f /tmp/duckdb-cli.tar.gz
fi

rm -f "$DB_PATH" "${DB_PATH}.wal"

echo "初始化 DuckDB $(duckdb --version) 确定性向量化种子数据……"
duckdb "$DB_PATH" <<'SQL'
CREATE TABLE orders (
  id BIGINT PRIMARY KEY,
  customer_id BIGINT NOT NULL,
  status VARCHAR NOT NULL,
  channel VARCHAR NOT NULL,
  total_cents INTEGER NOT NULL,
  shipped_at TIMESTAMP NULL,
  items STRUCT(sku VARCHAR, qty INTEGER, unit_cents INTEGER)[] NOT NULL,
  created_at TIMESTAMP NOT NULL
);

INSERT INTO orders
SELECT
  g AS id,
  ((g - 1) % 50) + 1 AS customer_id,
  CASE WHEN g % 7 = 0 THEN 'CANCELLED' WHEN g % 11 = 0 THEN 'PENDING' ELSE 'PAID' END AS status,
  CASE WHEN g % 3 = 0 THEN 'enterprise' ELSE 'self_serve' END AS channel,
  2000 + ((g * 5471) % 68000) AS total_cents,
  CASE
    WHEN g % 3 = 0 THEN NULL
    ELSE TIMESTAMP '2026-10-01 00:10:00' + to_seconds(g * 45)
  END AS shipped_at,
  CASE
    WHEN g = 15 THEN []::STRUCT(sku VARCHAR, qty INTEGER, unit_cents INTEGER)[]
    ELSE [
      {
        'sku': printf('SKU-%02d', (g % 20) + 1),
        'qty': CASE WHEN g % 25 = 0 THEN 5 ELSE (g % 3) + 1 END,
        'unit_cents': CASE WHEN g % 25 = 0 THEN 2600 ELSE 3800 + ((g * 83) % 3000) END
      },
      {
        'sku': printf('SKU-ACC-%02d', (g % 8) + 1),
        'qty': 1,
        'unit_cents': 1800
      }
    ]
  END AS items,
  TIMESTAMP '2026-10-01 00:00:00' + to_seconds(g * 30) AS created_at
FROM generate_series(1, 1000) AS t(g);

CREATE TABLE api_events (
  event_id BIGINT PRIMARY KEY,
  user_id VARCHAR NOT NULL,
  http_status INTEGER NOT NULL,
  latency_ms INTEGER NOT NULL,
  created_at TIMESTAMP NOT NULL
);

-- 故意留空 00:45 ~ 01:00 时间桶用于验证 generate_series + time_bucket 空桶补 0
INSERT INTO api_events
SELECT
  g AS event_id,
  printf('usr-%03d', (g % 85) + 1) AS user_id,
  CASE WHEN g % 19 = 0 THEN 503 WHEN g % 29 = 0 THEN 500 ELSE 200 END AS http_status,
  11 + ((g * 31) % 190) AS latency_ms,
  TIMESTAMP '2026-10-01 00:00:00' + to_seconds(g * 12) AS created_at
FROM generate_series(1, 600) AS t(g)
WHERE NOT (
  TIMESTAMP '2026-10-01 00:00:00' + to_seconds(g * 12) >= TIMESTAMP '2026-10-01 00:45:00'
  AND TIMESTAMP '2026-10-01 00:00:00' + to_seconds(g * 12) < TIMESTAMP '2026-10-01 01:00:00'
);

CREATE TABLE quotes (
  symbol VARCHAR NOT NULL,
  quote_ts TIMESTAMP NOT NULL,
  bid_price DECIMAL(10, 2) NOT NULL
);

INSERT INTO quotes VALUES
  ('NVDA', TIMESTAMP '2026-10-01 09:30:00', 138.20),
  ('NVDA', TIMESTAMP '2026-10-01 09:30:05', 138.45),
  ('NVDA', TIMESTAMP '2026-10-01 09:30:12', 138.90),
  ('MSFT', TIMESTAMP '2026-10-01 09:30:00', 442.10),
  ('MSFT', TIMESTAMP '2026-10-01 09:30:08', 442.60);

CREATE TABLE trades (
  trade_id INTEGER PRIMARY KEY,
  symbol VARCHAR NOT NULL,
  trade_ts TIMESTAMP NOT NULL,
  trade_price DECIMAL(10, 2) NOT NULL
);

INSERT INTO trades VALUES
  (1, 'NVDA', TIMESTAMP '2026-10-01 09:30:03', 138.30),
  (2, 'NVDA', TIMESTAMP '2026-10-01 09:30:09', 138.60),
  (3, 'NVDA', TIMESTAMP '2026-10-01 09:30:15', 139.05),
  (4, 'MSFT', TIMESTAMP '2026-10-01 09:30:06', 442.25),
  (5, 'MSFT', TIMESTAMP '2026-10-01 09:30:11', 442.80);

CREATE TABLE product_sales (
  sku VARCHAR PRIMARY KEY,
  category VARCHAR NOT NULL,
  product_name VARCHAR NOT NULL,
  revenue_cents BIGINT NOT NULL
);

INSERT INTO product_sales VALUES
  ('SKU-OLAP-01', '列式引擎组件', 'Parquet 向量化扫描器', 1280000),
  ('SKU-OLAP-02', '列式引擎组件', 'Arrow 零拷贝桥接层', 960000),
  ('SKU-OLAP-03', '列式引擎组件', 'CSV 并行嗅探器', 520000),
  ('SKU-LAKE-01', '湖仓一体扩展', 'Iceberg 元数据目录', 1150000),
  ('SKU-LAKE-02', '湖仓一体扩展', 'S3 分块预取缓存', 890000),
  ('SKU-LAKE-03', '湖仓一体扩展', 'Delta 日志读取器', 470000);

CREATE TABLE sensor_readings (
  sensor_id VARCHAR NOT NULL,
  ts TIMESTAMP NOT NULL,
  reading_c DECIMAL(5, 2) NULL
);

INSERT INTO sensor_readings VALUES
  ('rack-a1', TIMESTAMP '2026-10-01 08:00:00', 22.40),
  ('rack-a1', TIMESTAMP '2026-10-01 08:05:00', NULL),
  ('rack-a1', TIMESTAMP '2026-10-01 08:10:00', NULL),
  ('rack-a1', TIMESTAMP '2026-10-01 08:15:00', 23.10),
  ('rack-a1', TIMESTAMP '2026-10-01 08:20:00', NULL);

CREATE TABLE inventory (
  sku VARCHAR NOT NULL,
  stock INTEGER NOT NULL,
  updated_at TIMESTAMP NOT NULL
);

INSERT INTO inventory VALUES
  ('SKU-OLAP-01', 120, TIMESTAMP '2026-10-01 08:00:00'),
  ('SKU-OLAP-02', 85, TIMESTAMP '2026-10-01 08:00:00');
SQL

echo "DuckDB 种子数据准备完成。"
