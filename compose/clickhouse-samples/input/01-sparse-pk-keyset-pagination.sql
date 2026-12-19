-- 命中 MergeTree 稀疏主键前缀 service = 'payment' 并按元组游标翻页
SELECT
  span_id,
  service,
  endpoint,
  http_status,
  duration_ms,
  ts
FROM span_logs
WHERE service = 'payment'
  AND (ts, span_id) < (toDateTime('2026-10-01 01:00:00', 'UTC'), 12000)
ORDER BY ts DESC, span_id DESC
LIMIT 6;
