-- 标准 ON CONFLICT DO UPDATE 原地更新保留原 rowid（避免 INSERT OR REPLACE 误触发级联删除）
INSERT INTO feature_flags (flag_key, enabled, rollout_pct, updated_at)
VALUES
  ('checkout_v2', 1, 80, '2026-10-01 10:00:00'),
  ('smart_retry', 1, 25, '2026-10-01 10:00:00')
ON CONFLICT (flag_key) DO UPDATE SET
  enabled = excluded.enabled,
  rollout_pct = excluded.rollout_pct,
  updated_at = excluded.updated_at
RETURNING rowid AS sqlite_rowid, flag_key, enabled, rollout_pct, updated_at;
