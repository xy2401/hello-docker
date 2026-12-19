-- 原生 IGNORE NULLS 窗口修饰符实现传感器断续采样点前向填充（LOCF）
SELECT
  sensor_id,
  strftime(ts, '%H:%M:%S') AS sample_time,
  reading_c AS raw_reading_c,
  LAST_VALUE(reading_c IGNORE NULLS) OVER (
    PARTITION BY sensor_id
    ORDER BY ts
    ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
  ) AS locf_reading_c
FROM sensor_readings
ORDER BY sensor_id, ts;
