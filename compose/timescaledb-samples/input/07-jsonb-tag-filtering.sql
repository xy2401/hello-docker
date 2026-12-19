-- 时间窗 Chunk 裁剪叠加 JSONB GIN (jsonb_path_ops) 标签包含过滤
SELECT
  ts,
  device_id,
  tags->>'zone' AS zone,
  tags->>'firmware' AS firmware,
  temperature_c,
  power_w
FROM sensor_metrics
WHERE ts >= '2026-10-04 10:00:00+00'
  AND ts <  '2026-10-04 11:00:00+00'
  AND tags @> '{"zone": "cold-aisle", "firmware": "v2.4.1"}'::jsonb
ORDER BY ts DESC, device_id ASC
LIMIT 6;
