#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
DB_PATH="/tmp/shop_lab.sqlite"

if ! command -v sqlite3 >/dev/null 2>&1; then
  echo "在容器内安装官方 sqlite3 CLI……"
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq
  apt-get install -y -qq --no-install-recommends sqlite3 >/dev/null
fi

rm -f "$DB_PATH" "${DB_PATH}-wal" "${DB_PATH}-shm"

echo "初始化 SQLite $(sqlite3 --version | awk '{print $1}') 确定性种子数据与 FTS5 索引……"
sqlite3 "$DB_PATH" <<'SQL'
PRAGMA journal_mode = WAL;
PRAGMA foreign_keys = ON;

CREATE TABLE orders (
  id INTEGER PRIMARY KEY,
  customer_id INTEGER NOT NULL,
  status TEXT NOT NULL,
  coupon_code TEXT NULL,
  total_cents INTEGER NOT NULL,
  payload TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE INDEX idx_orders_cursor ON orders (status, updated_at DESC, id DESC);

WITH RECURSIVE seq(g) AS (
  SELECT 1
  UNION ALL
  SELECT g + 1 FROM seq WHERE g < 900
)
INSERT INTO orders (id, customer_id, status, coupon_code, total_cents, payload, updated_at)
SELECT
  g,
  ((g - 1) % 40) + 1,
  CASE WHEN g % 7 = 0 THEN 'CANCELLED' WHEN g % 11 = 0 THEN 'PENDING' ELSE 'PAID' END,
  CASE WHEN g % 3 = 0 THEN 'AUTUMN10' WHEN g % 8 = 0 THEN 'VIP50' ELSE NULL END,
  1800 + ((g * 6173) % 72000),
  json_object(
    'channel', CASE WHEN g % 4 = 0 THEN 'miniapp' ELSE 'web' END,
    'items', json_array(
      json_object(
        'sku', printf('SKU-%02d', (g % 20) + 1),
        'qty', CASE WHEN g % 35 = 0 THEN 5 ELSE (g % 3) + 1 END,
        'unit_cents', CASE WHEN g % 35 = 0 THEN 2400 ELSE 3600 + ((g * 97) % 4000) END
      ),
      json_object(
        'sku', printf('SKU-ACC-%02d', (g % 8) + 1),
        'qty', 1,
        'unit_cents', 9900
      )
    )
  ),
  datetime(unixepoch('2026-10-01 00:00:00') + g * 30, 'unixepoch')
FROM seq;

CREATE TABLE api_logs (
  id INTEGER PRIMARY KEY,
  endpoint TEXT NOT NULL,
  http_status INTEGER NOT NULL,
  latency_ms INTEGER NOT NULL,
  ts_epoch INTEGER NOT NULL
);

CREATE INDEX idx_api_logs_ts ON api_logs (ts_epoch);

-- 故意留空 00:45 ~ 01:00 时间桶用于验证空桶补 0
WITH RECURSIVE seq(g) AS (
  SELECT 1
  UNION ALL
  SELECT g + 1 FROM seq WHERE g < 500
)
INSERT INTO api_logs (id, endpoint, http_status, latency_ms, ts_epoch)
SELECT
  g,
  CASE WHEN g % 3 = 0 THEN '/api/checkout' ELSE '/api/search' END,
  CASE WHEN g % 19 = 0 THEN 503 WHEN g % 31 = 0 THEN 500 ELSE 200 END,
  10 + ((g * 29) % 180),
  unixepoch('2026-10-01 00:00:00') + g * 14
FROM seq
WHERE NOT (
  unixepoch('2026-10-01 00:00:00') + g * 14 >= unixepoch('2026-10-01 00:45:00')
  AND unixepoch('2026-10-01 00:00:00') + g * 14 < unixepoch('2026-10-01 01:00:00')
);

CREATE TABLE ledger_local (
  order_ref TEXT PRIMARY KEY,
  amount_cents INTEGER NOT NULL
);

CREATE TABLE ledger_gateway (
  order_ref TEXT PRIMARY KEY,
  amount_cents INTEGER NOT NULL
);

INSERT INTO ledger_local (order_ref, amount_cents) VALUES
  ('ORD-2026-001', 12800),
  ('ORD-2026-002', 25600),
  ('ORD-2026-003', 9900);

INSERT INTO ledger_gateway (order_ref, amount_cents) VALUES
  ('ORD-2026-001', 12800),
  ('ORD-2026-002', 25000),
  ('ORD-2026-004', 18800);

CREATE TABLE category_edges (
  parent_id INTEGER NOT NULL,
  child_id INTEGER NOT NULL,
  child_name TEXT NOT NULL,
  PRIMARY KEY (parent_id, child_id)
);

-- 包含真实可达有向环 1 -> 2 -> 4 -> 2
INSERT INTO category_edges (parent_id, child_id, child_name) VALUES
  (1, 2, '支付路由层'),
  (1, 3, '风控审计层'),
  (2, 4, '渠道重试节点'),
  (4, 2, '回指支付路由层（有向环边）'),
  (3, 5, '规则决策引擎');

CREATE TABLE product_sales (
  sku TEXT PRIMARY KEY,
  category TEXT NOT NULL,
  product_name TEXT NOT NULL,
  revenue_cents INTEGER NOT NULL
);

CREATE INDEX idx_sales_cat ON product_sales (category, revenue_cents DESC, sku ASC);

INSERT INTO product_sales (sku, category, product_name, revenue_cents) VALUES
  ('SKU-EMB-01', '嵌入式组件', 'SQLite WAL 同步模块', 640000),
  ('SKU-EMB-02', '嵌入式组件', 'FTS5 离线检索包', 510000),
  ('SKU-EMB-03', '嵌入式组件', '轻量键值缓存层', 290000),
  ('SKU-SYN-01', '边缘同步', '增量快照复制器', 880000),
  ('SKU-SYN-02', '边缘同步', '断点续传网关', 730000),
  ('SKU-SYN-03', '边缘同步', '端侧冲突合并器', 340000);

CREATE TABLE feature_flags (
  flag_key TEXT PRIMARY KEY,
  enabled INTEGER NOT NULL,
  rollout_pct INTEGER NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE TABLE flag_audit_refs (
  id INTEGER PRIMARY KEY,
  flag_key TEXT NOT NULL REFERENCES feature_flags(flag_key) ON DELETE CASCADE,
  note TEXT NOT NULL
);

INSERT INTO feature_flags (flag_key, enabled, rollout_pct, updated_at) VALUES
  ('checkout_v2', 1, 50, '2026-10-01 08:00:00'),
  ('dark_theme', 0, 0, '2026-10-01 08:00:00');

INSERT INTO flag_audit_refs (id, flag_key, note) VALUES
  (1, 'checkout_v2', '核心支付灰度开关外键引用');

CREATE VIRTUAL TABLE kb_docs USING fts5(
  title,
  body,
  tokenize = 'trigram'
);

INSERT INTO kb_docs (rowid, title, body) VALUES
  (101, '分布式事务一致性模式', '深入对比两阶段提交、TCC 补偿与基于本地消息表的分布式事务最终一致性落地方案。'),
  (102, 'SQLite WAL 并发读写调优', '启用 WAL 日志模式与 busy_timeout，避免单文件数据库并发写锁立即抛出 SQLITE_BUSY。'),
  (103, '跨服务库存扣减与分布式事务防重', '通过幂等唯一键与异步分布式事务编排保障高并发下单链路不超卖、不丢单。');

ANALYZE;
SQL

echo "SQLite 种子数据准备完成。"
