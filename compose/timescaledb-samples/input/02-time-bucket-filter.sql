-- time_bucket 15 分钟时间规整 + FILTER 条件聚合
SELECT
  time_bucket('15 minutes', ts) AS bucket,
  count(*) AS samples,
  count(*) FILTER (WHERE status_code >= 500) AS fault_samples,
  round(avg(temperature_c), 2) AS avg_temp_c,
  round(max(power_w), 2) AS peak_power_w
FROM sensor_metrics
WHERE ts >= '2026-10-03 00:00:00+00'
  AND ts <  '2026-10-03 01:30:00+00'
GROUP BY bucket
ORDER BY bucket;
