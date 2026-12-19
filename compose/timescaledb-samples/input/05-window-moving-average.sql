-- 窗口函数计算传感器近 3 点移动平均功率与相邻点位差值
SELECT
  ts,
  device_id,
  power_w,
  round(
    avg(power_w) OVER (
      PARTITION BY device_id
      ORDER BY ts
      ROWS BETWEEN 2 PRECEDING AND CURRENT ROW
    ),
    2
  ) AS moving_avg_3pt,
  power_w - lag(power_w) OVER (PARTITION BY device_id ORDER BY ts) AS delta_power_w
FROM sensor_metrics
WHERE device_id = 'dev-02'
  AND ts >= '2026-10-03 06:00:00+00'
  AND ts <  '2026-10-03 06:30:00+00'
ORDER BY ts;
