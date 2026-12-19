// UNWIND 生成 6 个连续 15 分钟窗口 + OPTIONAL MATCH 空桶补零与条件计数
UNWIND range(0, 5) AS slot
WITH
  slot,
  datetime('2026-10-01T00:00:00Z') + duration({minutes: slot * 15}) AS bucket_start,
  datetime('2026-10-01T00:00:00Z') + duration({minutes: (slot + 1) * 15}) AS bucket_end
OPTIONAL MATCH (e:ApiEvent)
WHERE datetime(e.ts) >= bucket_start AND datetime(e.ts) < bucket_end
RETURN
  toString(bucket_start) AS bucket_utc,
  count(e) AS total_requests,
  sum(CASE WHEN e IS NOT NULL AND e.status_code >= 500 THEN 1 ELSE 0 END) AS error_5xx,
  count(DISTINCT e.client_id) AS unique_clients
ORDER BY bucket_utc ASC;
