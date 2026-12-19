#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

export MYSQL_PWD="${MARIADB_ROOT_PASSWORD:-example}"
MARIADB_DB="${MARIADB_DATABASE:-shop_lab}"

echo "等待 MariaDB 11.8 就绪（最多 90 秒）……"
for ((i = 0; i < 90; i++)); do
  if mariadb -h 127.0.0.1 -uroot --protocol=tcp -Nse "SELECT 1" >/dev/null 2>&1; then
    break
  fi
  if (( i == 89 )); then
    echo "MariaDB 未能在 90 秒内就绪" >&2
    exit 1
  fi
  sleep 1
done

echo "初始化 MariaDB 11.8 shop_lab 确定性种子数据与索引……"
mariadb -h 127.0.0.1 -uroot --protocol=tcp --default-character-set=utf8mb4 "$MARIADB_DB" <<'SQL'
SET NAMES utf8mb4;
SET time_zone = '+00:00';

DROP TABLE IF EXISTS orders;
DROP TABLE IF EXISTS customers;
DROP TABLE IF EXISTS leaderboard;
DROP TABLE IF EXISTS api_logs;
DROP TABLE IF EXISTS categories;
DROP TABLE IF EXISTS product_sales;
DROP TABLE IF EXISTS api_quotas;

CREATE TABLE customers (
  id BIGINT PRIMARY KEY,
  name VARCHAR(64) NOT NULL,
  tier VARCHAR(16) NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_uca1400_ai_ci;

INSERT INTO customers (id, name, tier)
SELECT
  seq,
  CONCAT('Customer-', LPAD(seq, 3, '0')),
  CASE
    WHEN seq IN (1, 2, 3, 4) THEN 'VIP'
    WHEN seq % 5 = 0 THEN 'PLUS'
    ELSE 'STANDARD'
  END
FROM seq_1_to_60;

CREATE TABLE orders (
  id BIGINT PRIMARY KEY,
  customer_id BIGINT NOT NULL,
  status VARCHAR(16) NOT NULL,
  coupon_code VARCHAR(32) NULL,
  total_cents INT NOT NULL,
  payload JSON NOT NULL,
  channel_virtual VARCHAR(32) AS (JSON_VALUE(payload, '$.channel')) VIRTUAL,
  created_at DATETIME NOT NULL,
  INDEX idx_orders_cursor (status, created_at DESC, id DESC),
  INDEX idx_orders_channel (channel_virtual, id),
  CONSTRAINT fk_orders_customer FOREIGN KEY (customer_id) REFERENCES customers(id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_uca1400_ai_ci;

INSERT INTO orders (id, customer_id, status, coupon_code, total_cents, payload, created_at)
SELECT
  seq AS id,
  ((seq - 1) % 60) + 1 AS customer_id,
  CASE WHEN seq % 7 = 0 THEN 'CANCELLED' WHEN seq % 11 = 0 THEN 'PENDING' ELSE 'PAID' END AS status,
  CASE WHEN seq % 3 = 0 THEN 'AUTUMN10' WHEN seq % 8 = 0 THEN 'VIP50' ELSE NULL END AS coupon_code,
  1500 + ((seq * 7919) % 85000) AS total_cents,
  JSON_OBJECT(
    'channel', CASE
      WHEN seq % 15 = 0 THEN 'enterprise_api'
      WHEN seq % 3 = 0 THEN 'mobile_app'
      ELSE 'web_checkout'
    END,
    'region', CASE seq % 3
      WHEN 0 THEN 'cn-east'
      WHEN 1 THEN 'cn-north'
      ELSE 'ap-sg'
    END,
    'items', CASE
      WHEN seq = 15 THEN JSON_ARRAY()
      ELSE JSON_ARRAY(
        JSON_OBJECT(
          'sku', CONCAT('SKU-', LPAD((seq % 25) + 1, 2, '0')),
          'qty', (seq % 3) + 1,
          'unit_cents', 2500 + ((seq * 131) % 6000)
        ),
        JSON_OBJECT(
          'sku', CONCAT('SKU-ACC-', LPAD((seq % 10) + 1, 2, '0')),
          'qty', 1,
          'unit_cents', 1500
        )
      )
    END
  ) AS payload,
  TIMESTAMPADD(SECOND, seq * 30, TIMESTAMP('2026-10-01 00:00:00')) AS created_at
FROM seq_1_to_1200;

CREATE TABLE leaderboard (
  player_id INT PRIMARY KEY,
  nickname VARCHAR(64) NOT NULL,
  score INT NOT NULL,
  INDEX idx_leaderboard_score (score DESC, player_id ASC)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_uca1400_ai_ci;

INSERT INTO leaderboard (player_id, nickname, score) VALUES
  (101, 'Aurora', 980),
  (102, 'Borealis', 950),
  (103, 'Cygnus', 910),
  (104, 'Draco', 880),
  (105, 'Eclipse', 880),
  (106, 'Falcon', 880),
  (107, 'Glacier', 820);

CREATE TABLE api_logs (
  id BIGINT PRIMARY KEY,
  endpoint VARCHAR(64) NOT NULL,
  http_status INT NOT NULL,
  latency_ms INT NOT NULL,
  created_at DATETIME NOT NULL,
  INDEX idx_api_logs_created (created_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_uca1400_ai_ci;

-- 故意留空 00:45 ~ 01:00 时间桶用于验证 seq_0_to_7 空桶补 0
INSERT INTO api_logs (id, endpoint, http_status, latency_ms, created_at)
SELECT
  seq,
  CASE WHEN seq % 3 = 0 THEN '/api/orders' ELSE '/api/catalog' END,
  CASE WHEN seq % 19 = 0 THEN 503 WHEN seq % 29 = 0 THEN 500 ELSE 200 END,
  12 + ((seq * 37) % 240),
  TIMESTAMPADD(SECOND, seq * 14, TIMESTAMP('2026-10-01 00:00:00'))
FROM seq_1_to_500
WHERE NOT (
  TIMESTAMPADD(SECOND, seq * 14, TIMESTAMP('2026-10-01 00:00:00')) >= '2026-10-01 00:45:00'
  AND TIMESTAMPADD(SECOND, seq * 14, TIMESTAMP('2026-10-01 00:00:00')) < '2026-10-01 01:00:00'
);

CREATE TABLE categories (
  id INT PRIMARY KEY,
  parent_id INT NULL,
  name VARCHAR(64) NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_uca1400_ai_ci;

INSERT INTO categories (id, parent_id, name) VALUES
  (1, NULL, '数据库体系'),
  (2, 1, '关系型引擎'),
  (3, 1, '时序与列式引擎'),
  (4, 2, 'MariaDB 11.8 LTS'),
  (10, 2, '环形引用节点 A'),
  (11, 10, '环形引用节点 B');
UPDATE categories SET parent_id = 11 WHERE id = 10;

CREATE TABLE product_sales (
  sku VARCHAR(32) PRIMARY KEY,
  category VARCHAR(32) NOT NULL,
  product_name VARCHAR(64) NOT NULL,
  revenue_cents BIGINT NOT NULL,
  INDEX idx_sales_cat_rev (category, revenue_cents DESC, sku ASC)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_uca1400_ai_ci;

INSERT INTO product_sales (sku, category, product_name, revenue_cents) VALUES
  ('SKU-DB-01', '存储组件', 'NVMe 高速缓存盘', 920000),
  ('SKU-DB-02', '存储组件', '企业级 RAID 控制器', 780000),
  ('SKU-DB-03', '存储组件', 'SAS 扩展背板', 410000),
  ('SKU-NET-01', '网络设备', '25G 万兆网卡', 860000),
  ('SKU-NET-02', '网络设备', 'TOR 核心交换机', 1450000),
  ('SKU-NET-03', '网络设备', '光纤模块套件', 320000);

CREATE TABLE api_quotas (
  app_id VARCHAR(32) PRIMARY KEY,
  daily_limit INT NOT NULL,
  used_calls INT NOT NULL,
  updated_at DATETIME NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_uca1400_ai_ci;

INSERT INTO api_quotas (app_id, daily_limit, used_calls, updated_at) VALUES
  ('app-checkout', 50000, 1400, '2026-10-01 09:00:00'),
  ('app-analytics', 20000, 350, '2026-10-01 09:00:00');

ANALYZE TABLE customers, orders, leaderboard, api_logs, categories, product_sales, api_quotas;
SQL

echo "MariaDB 11.8 种子数据与统计信息准备完成。"
