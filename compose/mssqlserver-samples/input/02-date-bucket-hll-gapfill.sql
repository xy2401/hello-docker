-- SQL Server 2022+ GENERATE_SERIES + DATE_BUCKET + APPROX_COUNT_DISTINCT (HLL) 空桶补 0
WITH spine AS (
  SELECT DATEADD(MINUTE, value * 15, CAST('2026-10-01T00:00:00' AS DATETIME2(0))) AS bucket
  FROM GENERATE_SERIES(0, 7, 1)
),
agg AS (
  SELECT
    DATE_BUCKET(MINUTE, 15, created_at, CAST('2026-10-01T00:00:00' AS DATETIME2(0))) AS bucket,
    COUNT(*) AS total_requests,
    SUM(CASE WHEN http_status >= 500 THEN 1 ELSE 0 END) AS error_5xx,
    APPROX_COUNT_DISTINCT(client_id) AS approx_clients,
    CAST(ROUND(AVG(CAST(latency_ms AS DECIMAL(10, 2))), 1) AS DECIMAL(10, 1)) AS avg_latency_ms
  FROM dbo.api_logs
  WHERE created_at >= '2026-10-01T00:00:00'
    AND created_at <  '2026-10-01T02:00:00'
  GROUP BY DATE_BUCKET(MINUTE, 15, created_at, CAST('2026-10-01T00:00:00' AS DATETIME2(0)))
)
SELECT
  CONVERT(VARCHAR(19), s.bucket, 120) AS bucket_utc,
  COALESCE(a.total_requests, 0) AS total_requests,
  COALESCE(a.error_5xx, 0) AS error_5xx,
  COALESCE(a.approx_clients, 0) AS approx_clients,
  a.avg_latency_ms
FROM spine AS s
LEFT JOIN agg AS a ON a.bucket = s.bucket
ORDER BY s.bucket;
