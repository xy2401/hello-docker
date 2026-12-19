-- FILTER 条件聚合 + date_bin 15 分钟分桶 + generate_series 空桶补 0
WITH spine AS (
  SELECT gs AS bucket
  FROM generate_series(
    TIMESTAMPTZ '2026-10-01 00:00:00+00',
    TIMESTAMPTZ '2026-10-01 01:45:00+00',
    INTERVAL '15 minutes'
  ) AS gs
),
agg AS (
  SELECT
    date_bin('15 minutes', created_at, TIMESTAMPTZ '2026-10-01 00:00:00+00') AS bucket,
    COUNT(*) AS total_requests,
    COUNT(*) FILTER (WHERE http_status >= 500) AS error_5xx,
    ROUND(AVG(latency_ms)::numeric, 1) AS avg_latency_ms
  FROM api_logs
  WHERE created_at >= TIMESTAMPTZ '2026-10-01 00:00:00+00'
    AND created_at <  TIMESTAMPTZ '2026-10-01 02:00:00+00'
  GROUP BY 1
)
SELECT
  spine.bucket,
  COALESCE(agg.total_requests, 0) AS total_requests,
  COALESCE(agg.error_5xx, 0) AS error_5xx,
  agg.avg_latency_ms
FROM spine
LEFT JOIN agg USING (bucket)
ORDER BY spine.bucket;
