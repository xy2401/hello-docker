-- MariaDB 原生支持在 INSERT ... ON DUPLICATE KEY UPDATE 末尾直接附加 RETURNING
INSERT INTO api_quotas (app_id, daily_limit, used_calls, updated_at)
VALUES
  ('app-checkout', 50000, 120, TIMESTAMP('2026-10-01 09:30:00')),
  ('app-new-bot', 10000, 15, TIMESTAMP('2026-10-01 09:30:00'))
ON DUPLICATE KEY UPDATE
  used_calls = api_quotas.used_calls + VALUES(used_calls),
  updated_at = VALUES(updated_at)
RETURNING app_id, daily_limit, used_calls, updated_at;
