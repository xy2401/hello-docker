-- generate_series 连续时间轴 + time_bucket + FILTER + approx_count_distinct + GROUP BY ALL
WITH spine AS (
  SELECT unnest(
    generate_series(
      TIMESTAMP '2026-10-01 00:00:00',
      TIMESTAMP '2026-10-01 01:45:00',
      INTERVAL '15 minutes'
    )
  ) AS bucket
),
agg AS (
  SELECT
    time_bucket(INTERVAL '15 minutes', created_at) AS bucket,
    COUNT(*) AS total_events,
    COUNT(*) FILTER (WHERE http_status >= 500) AS error_5xx,
    approx_count_distinct(user_id) AS approx_uv,
    ROUND(AVG(latency_ms), 1) AS avg_latency_ms
  FROM api_events
  WHERE created_at >= TIMESTAMP '2026-10-01 00:00:00'
    AND created_at <  TIMESTAMP '2026-10-01 02:00:00'
  GROUP BY ALL
)
SELECT
  strftime(s.bucket, '%Y-%m-%d %H:%M:%S') AS bucket_utc,
  COALESCE(a.total_events, 0) AS total_events,
  COALESCE(a.error_5xx, 0) AS error_5xx,
  COALESCE(a.approx_uv, 0) AS approx_uv,
  a.avg_latency_ms
FROM spine AS s
LEFT JOIN agg AS a USING (bucket)
ORDER BY s.bucket;
