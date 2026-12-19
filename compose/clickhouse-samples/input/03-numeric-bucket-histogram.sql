-- intDiv 耗时等宽分桶直方图与桶内 P95 延迟统计
SELECT
  intDiv(duration_ms, 100) * 100 AS latency_bucket_ms,
  count() AS span_count,
  round(avg(duration_ms), 1) AS avg_ms,
  round(quantile(0.95)(duration_ms), 1) AS p95_ms
FROM span_logs
WHERE service = 'checkout'
GROUP BY latency_bucket_ms
ORDER BY latency_bucket_ms ASC;
