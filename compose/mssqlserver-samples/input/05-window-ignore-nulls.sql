-- SQL Server 2022 原生 LAST_VALUE (...) IGNORE NULLS 前向填充传感器缺失读数
SELECT
  sensor_id,
  CONVERT(VARCHAR(8), sample_ts, 108) AS sample_time,
  reading_c AS raw_reading_c,
  LAST_VALUE(reading_c) IGNORE NULLS OVER (
    PARTITION BY sensor_id
    ORDER BY sample_ts
    ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
  ) AS locf_reading_c
FROM dbo.sensor_readings
ORDER BY sensor_id, sample_ts;
