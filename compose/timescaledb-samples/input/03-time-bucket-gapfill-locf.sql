-- 原生 time_bucket_gapfill：locf / interpolate 须作为该层 SELECT 顶层表达式调用
WITH gapfilled AS (
  SELECT
    time_bucket_gapfill('15 minutes', ts) AS bucket,
    COALESCE(count(*), 0) AS sample_count,
    locf(round(avg(temperature_c), 2)) AS temp_locf_c,
    interpolate(avg(power_w::float8)) AS power_interp_w
  FROM sensor_metrics
  WHERE device_id = 'dev-01'
    AND ts >= '2026-10-03 00:45:00+00'
    AND ts <  '2026-10-03 02:15:00+00'
  GROUP BY bucket
)
SELECT
  bucket,
  sample_count,
  temp_locf_c,
  round(power_interp_w::numeric, 2) AS power_interp_w
FROM gapfilled
ORDER BY bucket;
