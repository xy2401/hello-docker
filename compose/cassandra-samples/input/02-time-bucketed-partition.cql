-- 复合时间桶分区键 ((device_id, day_bucket)) 限制单分区体积并按时间窗口切片
SELECT device_id, day_bucket, ts, cpu_pct, mem_mb
FROM shop_lab.telemetry_by_device_day
WHERE device_id = 'edge-gw-01'
  AND day_bucket = '2026-10-01'
  AND ts >= '2026-10-01 00:00:00+0000'
  AND ts < '2026-10-01 01:15:00+0000';
