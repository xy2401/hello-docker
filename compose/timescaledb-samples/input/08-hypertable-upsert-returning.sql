-- 超表幂等 Upsert：唯一键包含时间分区列 (device_id, ts)，修正迟到补报点位并原子返回
INSERT INTO sensor_metrics (ts, device_id, temperature_c, power_w, status_code, tags)
VALUES
  ('2026-10-04 23:55:00+00', 'dev-01', 24.80, 412.50, 200, '{"zone":"cold-aisle","firmware":"v2.4.1","replayed":true}'::jsonb),
  ('2026-10-04 23:58:00+00', 'dev-01', 25.10, 418.00, 200, '{"zone":"cold-aisle","firmware":"v2.4.1","late_arrival":true}'::jsonb)
ON CONFLICT (device_id, ts) DO UPDATE
SET
  temperature_c = EXCLUDED.temperature_c,
  power_w = EXCLUDED.power_w,
  status_code = EXCLUDED.status_code,
  tags = sensor_metrics.tags || EXCLUDED.tags
RETURNING device_id, ts, temperature_c, power_w, tags;
