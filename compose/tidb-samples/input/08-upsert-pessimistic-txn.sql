-- 悲观事务幂等 Upsert：TiDB 8.5 仍使用 VALUES(col) 引用待插入新值（暂不支持 MySQL 8.0.19+ 的 AS new 别名）
INSERT INTO api_quotas (app_id, daily_limit, used_calls, updated_at)
VALUES
  ('app-checkout', 50000, 260, '2026-10-01 09:30:00'),
  ('app-tidb-sync', 15000, 40, '2026-10-01 09:30:00')
ON DUPLICATE KEY UPDATE
  daily_limit = VALUES(daily_limit),
  used_calls = api_quotas.used_calls + VALUES(used_calls),
  updated_at = VALUES(updated_at);
