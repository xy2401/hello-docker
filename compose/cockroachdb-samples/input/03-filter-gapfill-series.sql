-- generate_series 连续 15 分钟时间轴 + FILTER 条件聚合空桶补 0
WITH spine AS (
  SELECT generate_series(
    '2026-10-01 00:00:00+00'::timestamptz,
    '2026-10-01 01:45:00+00'::timestamptz,
    INTERVAL '15 minutes'
  ) AS bucket
),
agg AS (
  SELECT
    (
      '2026-10-01 00:00:00+00'::timestamptz
      + (floor(extract(epoch FROM created_at - '2026-10-01 00:00:00+00'::timestamptz) / 900) * 900) * INTERVAL '1 second'
    ) AS bucket,
    count(*) AS total_requests,
    count(*) FILTER (WHERE http_status >= 500) AS error_5xx,
    count(DISTINCT client_id) AS unique_clients,
    round(avg(latency_ms)::numeric, 1) AS avg_latency_ms
  FROM api_logs
  WHERE created_at >= '2026-10-01 00:00:00+00'
    AND created_at <  '2026-10-01 02:00:00+00'
  GROUP BY 1
)
SELECT
  to_char(s.bucket, 'YYYY-MM-DD HH24:MI:SS') AS bucket_utc,
  COALESCE(a.total_requests, 0) AS total_requests,
  COALESCE(a.error_5xx, 0) AS error_5xx,
  COALESCE(a.unique_clients, 0) AS unique_clients,
  a.avg_latency_ms
FROM spine AS s
LEFT JOIN agg AS a USING (bucket)
ORDER BY s.bucket;
