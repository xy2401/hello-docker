-- 递归 CTE 连续 15 分钟时间轴 + 条件聚合空桶补 0
WITH RECURSIVE buckets AS (
  SELECT CAST('2026-10-01 00:00:00' AS DATETIME) AS bucket
  UNION ALL
  SELECT TIMESTAMPADD(MINUTE, 15, bucket)
  FROM buckets
  WHERE bucket < '2026-10-01 01:45:00'
),
agg AS (
  SELECT
    FROM_UNIXTIME(FLOOR(UNIX_TIMESTAMP(created_at) / 900) * 900) AS bucket,
    COUNT(*) AS total_requests,
    CAST(SUM(CASE WHEN http_status >= 500 THEN 1 ELSE 0 END) AS SIGNED) AS error_5xx,
    COUNT(DISTINCT client_id) AS unique_clients,
    ROUND(AVG(latency_ms), 1) AS avg_latency_ms
  FROM api_logs
  WHERE created_at >= '2026-10-01 00:00:00'
    AND created_at <  '2026-10-01 02:00:00'
  GROUP BY bucket
)
SELECT
  b.bucket,
  COALESCE(a.total_requests, 0) AS total_requests,
  COALESCE(a.error_5xx, 0) AS error_5xx,
  COALESCE(a.unique_clients, 0) AS unique_clients,
  a.avg_latency_ms
FROM buckets AS b
LEFT JOIN agg AS a ON a.bucket = b.bucket
ORDER BY b.bucket;
