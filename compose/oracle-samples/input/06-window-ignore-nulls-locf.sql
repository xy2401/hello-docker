-- LAST_VALUE (... IGNORE NULLS) 原生前向填充传感器断续采样点
SELECT
  sensor_id,
  TO_CHAR(sample_ts, 'HH24:MI:SS') AS sample_time,
  reading_c AS raw_reading_c,
  LAST_VALUE(reading_c IGNORE NULLS) OVER (
    PARTITION BY sensor_id
    ORDER BY sample_ts
    ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
  ) AS locf_reading_c
FROM sensor_readings
ORDER BY sensor_id, sample_ts;
