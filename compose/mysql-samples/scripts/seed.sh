#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

export MYSQL_PWD="${MYSQL_ROOT_PASSWORD:-example}"
MYSQL_DB="${MYSQL_DATABASE:-shop_lab}"

echo "等待 MySQL 8.4 就绪（最多 90 秒）……"
for ((i = 0; i < 90; i++)); do
  if mysql -h 127.0.0.1 -uroot --protocol=tcp -Nse "SELECT 1" >/dev/null 2>&1; then
    break
  fi
  if (( i == 89 )); then
    echo "MySQL 未能在 90 秒内就绪" >&2
    exit 1
  fi
  sleep 1
done

echo "初始化 MySQL 8.4 shop_lab 确定性种子数据与索引……"
mysql -h 127.0.0.1 -uroot --protocol=tcp --default-character-set=utf8mb4 "$MYSQL_DB" <<'SQL'
SET NAMES utf8mb4;
SET time_zone = '+00:00';
SET cte_max_recursion_depth = 5000;

DROP TABLE IF EXISTS orders;
DROP TABLE IF EXISTS customers;
DROP TABLE IF EXISTS api_logs;
DROP TABLE IF EXISTS categories;
DROP TABLE IF EXISTS product_sales;
DROP TABLE IF EXISTS kb_articles;

CREATE TABLE customers (
  id BIGINT PRIMARY KEY,
  name VARCHAR(64) NOT NULL,
  tier VARCHAR(16) NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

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
  items JSON NOT NULL,
  created_at DATETIME NOT NULL,
  INDEX idx_orders_cursor (status, created_at DESC, id DESC),
  INDEX idx_orders_customer_total (customer_id, status, total_cents DESC, id DESC),
  INDEX idx_orders_tags_mv ((CAST(tags->'$' AS CHAR(32) ARRAY))),
  CONSTRAINT fk_orders_customer FOREIGN KEY (customer_id) REFERENCES customers(id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

-- Customer 4 不生成订单（验证 LEFT JOIN LATERAL 保留空父行）
INSERT INTO orders (id, customer_id, status, coupon_code, total_cents, shipped_at, tags, items, created_at)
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
  1200 + ((g * 7919) % 85000) AS total_cents,
  CASE
    WHEN g % 4 = 0 THEN NULL
    ELSE TIMESTAMPADD(SECOND, g * 45 + 600, TIMESTAMP('2026-10-01 00:00:00'))
  END AS shipped_at,
  CASE
    WHEN g % 80 = 0 THEN JSON_ARRAY('flash_sale', 'featured')
    WHEN g % 5 = 0 THEN JSON_ARRAY('member_day')
    ELSE JSON_ARRAY('regular')
  END AS tags,
  JSON_ARRAY(
    JSON_OBJECT(
      'sku', CONCAT('SKU-', LPAD((g % 25) + 1, 2, '0')),
      'qty', (g % 3) + 1,
      'unit_cents', 2500 + ((g * 131) % 6000)
    ),
    JSON_OBJECT(
      'sku', CONCAT('SKU-ACC-', LPAD((g % 10) + 1, 2, '0')),
      'qty', 1,
      'unit_cents', 1500
    )
  ) AS items,
  TIMESTAMPADD(SECOND, g * 30, TIMESTAMP('2026-10-01 00:00:00')) AS created_at
FROM seq;

CREATE TABLE api_logs (
  id BIGINT PRIMARY KEY,
  endpoint VARCHAR(64) NOT NULL,
  http_status INT NOT NULL,
  latency_ms INT NOT NULL,
  created_at DATETIME NOT NULL,
  INDEX idx_api_logs_created (created_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

-- 故意留空 00:45 ~ 01:00 时间桶用于验证空桶补 0
INSERT INTO api_logs (id, endpoint, http_status, latency_ms, created_at)
WITH RECURSIVE seq AS (
  SELECT 1 AS g
  UNION ALL
  SELECT g + 1 FROM seq WHERE g < 500
)
SELECT
  g,
  CASE WHEN g % 3 = 0 THEN '/api/orders' ELSE '/api/catalog' END,
  CASE WHEN g % 19 = 0 THEN 503 WHEN g % 29 = 0 THEN 500 ELSE 200 END,
  12 + ((g * 37) % 240),
  TIMESTAMPADD(SECOND, g * 14, TIMESTAMP('2026-10-01 00:00:00'))
FROM seq
WHERE NOT (
  TIMESTAMPADD(SECOND, g * 14, TIMESTAMP('2026-10-01 00:00:00')) >= '2026-10-01 00:45:00'
  AND TIMESTAMPADD(SECOND, g * 14, TIMESTAMP('2026-10-01 00:00:00')) < '2026-10-01 01:00:00'
);

CREATE TABLE categories (
  id INT PRIMARY KEY,
  parent_id INT NULL,
  name VARCHAR(64) NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

INSERT INTO categories (id, parent_id, name) VALUES
  (1, NULL, '数据库体系'),
  (2, 1, '关系型引擎'),
  (3, 1, '分析与搜索引擎'),
  (4, 2, 'MySQL 8.4 LTS'),
  (10, 2, '环形引用节点 A'),
  (11, 10, '环形引用节点 B');
UPDATE categories SET parent_id = 11 WHERE id = 10;

CREATE TABLE product_sales (
  sku VARCHAR(32) PRIMARY KEY,
  category VARCHAR(32) NOT NULL,
  product_name VARCHAR(64) NOT NULL,
  revenue_cents BIGINT NOT NULL,
  INDEX idx_sales_cat_rev (category, revenue_cents DESC, sku ASC)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

INSERT INTO product_sales (sku, category, product_name, revenue_cents) VALUES
  ('SKU-DB-01', '存储组件', 'NVMe 高速缓存盘', 920000),
  ('SKU-DB-02', '存储组件', '企业级 RAID 控制器', 780000),
  ('SKU-DB-03', '存储组件', 'SAS 扩展背板', 410000),
  ('SKU-NET-01', '网络设备', '25G 万兆网卡', 860000),
  ('SKU-NET-02', '网络设备', 'TOR 核心交换机', 1450000),
  ('SKU-NET-03', '网络设备', '光纤模块套件', 320000);

CREATE TABLE kb_articles (
  id INT PRIMARY KEY,
  title VARCHAR(128) NOT NULL,
  summary TEXT NOT NULL,
  FULLTEXT INDEX ft_kb_ngram (title, summary) WITH PARSER ngram
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

INSERT INTO kb_articles (id, title, summary) VALUES
  (1, '分布式事务与隔离级别实践', '详解两阶段提交、MVCC 快照读以及跨分片分布式事务的一致性权衡。'),
  (2, 'InnoDB 多值索引与 JSON 查询调优', '利用 CAST ARRAY 多值索引加速 JSON 标签数组检索并降低回表扫描。'),
  (3, '高并发库存扣减与分布式事务防超卖', '对比悲观行锁、乐观版本号与异步分布式事务补偿在秒杀场景下的吞吐表现。'),
  (4, '游标深分页与复合索引最左前缀设计', '避免大偏移量 LIMIT OFFSET 全扫，改用有序复合游标稳定翻页。');

ANALYZE TABLE customers, orders, api_logs, categories, product_sales, kb_articles;
SQL

echo "MySQL 8.4 种子数据与统计信息准备完成。"
