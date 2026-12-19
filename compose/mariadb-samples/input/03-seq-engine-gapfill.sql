-- 利用 MariaDB 内置虚拟序列引擎 seq_0_to_7 免递归生成 15 分钟刻度轴并对空白桶补 0
SELECT
  TIMESTAMP('2026-10-01 00:00:00') + INTERVAL (s.seq * 15) MINUTE AS bucket,
  COALESCE(a.total_requests, 0) AS total_requests,
  COALESCE(a.error_5xx, 0) AS error_5xx,
  a.avg_latency_ms
FROM seq_0_to_7 AS s
LEFT JOIN (
  SELECT
    FROM_UNIXTIME(FLOOR(UNIX_TIMESTAMP(created_at) / 900) * 900) AS bucket,
    COUNT(*) AS total_requests,
    CAST(SUM(CASE WHEN http_status >= 500 THEN 1 ELSE 0 END) AS SIGNED) AS error_5xx,
    ROUND(AVG(latency_ms), 1) AS avg_latency_ms
  FROM api_logs
  WHERE created_at >= '2026-10-01 00:00:00'
    AND created_at <  '2026-10-01 02:00:00'
  GROUP BY bucket
) AS a ON a.bucket = TIMESTAMP('2026-10-01 00:00:00') + INTERVAL (s.seq * 15) MINUTE
ORDER BY bucket;
