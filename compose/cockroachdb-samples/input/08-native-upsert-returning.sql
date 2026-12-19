-- CockroachDB 专有免读盲写 UPSERT INTO 单批次覆盖并 RETURNING 最新配额状态
UPSERT INTO api_quotas (app_id, daily_limit, used_calls, updated_at)
VALUES
  ('app-checkout', 60000, 1650, '2026-10-01 09:30:00+00'::timestamptz),
  ('app-crdb-cdc', 25000, 90, '2026-10-01 09:30:00+00'::timestamptz)
RETURNING app_id, daily_limit, used_calls, to_char(updated_at, 'YYYY-MM-DD HH24:MI:SS') AS updated_at_utc;
