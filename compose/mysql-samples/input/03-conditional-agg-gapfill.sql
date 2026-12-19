-- 递归 CTE 生成连续 15 分钟刻度轴 + SUM(CASE) 条件计数 + 空桶补 0
WITH RECURSIVE spine AS (
  SELECT TIMESTAMP('2026-10-01 00:00:00') AS bucket
  UNION ALL
  SELECT bucket + INTERVAL 15 MINUTE
  FROM spine
  WHERE bucket < TIMESTAMP('2026-10-01 01:45:00')
),
agg AS (
  SELECT
    FROM_UNIXTIME(FLOOR(UNIX_TIMESTAMP(created_at) / 900) * 900) AS bucket,
    COUNT(*) AS total_requests,
    SUM(CASE WHEN http_status >= 500 THEN 1 ELSE 0 END) AS error_5xx,
    ROUND(AVG(latency_ms), 1) AS avg_latency_ms
  FROM api_logs
  WHERE created_at >= '2026-10-01 00:00:00'
    AND created_at <  '2026-10-01 02:00:00'
  GROUP BY bucket
)
SELECT
  s.bucket,
  COALESCE(a.total_requests, 0) AS total_requests,
  CAST(COALESCE(a.error_5xx, 0) AS SIGNED) AS error_5xx,
  a.avg_latency_ms
FROM spine AS s
LEFT JOIN agg AS a ON s.bucket = a.bucket
ORDER BY s.bucket;
