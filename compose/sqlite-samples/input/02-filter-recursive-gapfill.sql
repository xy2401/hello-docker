-- FILTER 条件聚合 + 递归 CTE 生成连续 15 分钟时间轴补 0
WITH RECURSIVE buckets(bucket_epoch) AS (
  SELECT unixepoch('2026-10-01 00:00:00')
  UNION ALL
  SELECT bucket_epoch + 900
  FROM buckets
  WHERE bucket_epoch + 900 < unixepoch('2026-10-01 02:00:00')
),
agg AS (
  SELECT
    (ts_epoch / 900) * 900 AS bucket_epoch,
    COUNT(*) AS total_requests,
    COUNT(*) FILTER (WHERE http_status >= 500) AS error_5xx,
    ROUND(AVG(latency_ms), 1) AS avg_latency_ms
  FROM api_logs
  WHERE ts_epoch >= unixepoch('2026-10-01 00:00:00')
    AND ts_epoch <  unixepoch('2026-10-01 02:00:00')
  GROUP BY bucket_epoch
)
SELECT
  datetime(b.bucket_epoch, 'unixepoch') AS bucket_utc,
  COALESCE(a.total_requests, 0) AS total_requests,
  COALESCE(a.error_5xx, 0) AS error_5xx,
  a.avg_latency_ms
FROM buckets AS b
LEFT JOIN agg AS a ON a.bucket_epoch = b.bucket_epoch
ORDER BY b.bucket_epoch;
