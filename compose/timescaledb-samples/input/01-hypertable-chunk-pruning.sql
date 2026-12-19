-- 左闭右开时间窗仅命中 2026-10-03 当天单个 Chunk + 行值复合游标翻页
SELECT
  ts,
  device_id,
  temperature_c,
  power_w,
  status_code
FROM sensor_metrics
WHERE ts >= '2026-10-03 08:00:00+00'
  AND ts <  '2026-10-03 09:00:00+00'
  AND (ts, device_id) < ('2026-10-03 08:45:00+00'::timestamptz, 'dev-05')
ORDER BY ts DESC, device_id DESC
LIMIT 6;
