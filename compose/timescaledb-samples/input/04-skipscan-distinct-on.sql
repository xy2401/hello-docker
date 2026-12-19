-- DISTINCT ON 命中复合索引 (device_id, ts DESC) 触发 TimescaleDB Custom Scan (SkipScan)
SELECT DISTINCT ON (device_id)
  device_id,
  ts AS latest_ts,
  temperature_c,
  power_w,
  status_code
FROM sensor_metrics
ORDER BY device_id ASC, ts DESC
LIMIT 6;
