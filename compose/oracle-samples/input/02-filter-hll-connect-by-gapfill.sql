-- Oracle 26ai FILTER (WHERE ...) 条件聚合 + APPROX_COUNT_DISTINCT (HLL) + CONNECT BY 空桶补 0
WITH spine AS (
  SELECT TIMESTAMP '2026-10-01 00:00:00' + NUMTODSINTERVAL((LEVEL - 1) * 15, 'MINUTE') AS bucket
  FROM dual
  CONNECT BY LEVEL <= 8
),
agg AS (
  SELECT
    TIMESTAMP '2026-10-01 00:00:00'
      + NUMTODSINTERVAL(FLOOR(((CAST(created_at AS DATE) - DATE '2026-10-01') * 1440) / 15) * 15, 'MINUTE') AS bucket,
    COUNT(*) AS total_requests,
    COUNT(*) FILTER (WHERE http_status >= 500) AS error_5xx,
    APPROX_COUNT_DISTINCT(client_id) AS approx_clients,
    ROUND(AVG(latency_ms), 1) AS avg_latency_ms
  FROM api_logs
  WHERE created_at >= TIMESTAMP '2026-10-01 00:00:00'
    AND created_at <  TIMESTAMP '2026-10-01 02:00:00'
  GROUP BY
    TIMESTAMP '2026-10-01 00:00:00'
      + NUMTODSINTERVAL(FLOOR(((CAST(created_at AS DATE) - DATE '2026-10-01') * 1440) / 15) * 15, 'MINUTE')
)
SELECT
  TO_CHAR(s.bucket, 'YYYY-MM-DD HH24:MI:SS') AS bucket_utc,
  NVL(a.total_requests, 0) AS total_requests,
  NVL(a.error_5xx, 0) AS error_5xx,
  NVL(a.approx_clients, 0) AS approx_clients,
  a.avg_latency_ms
FROM spine s
LEFT JOIN agg a ON a.bucket = s.bucket
ORDER BY s.bucket;
