#!/usr/bin/env sh
set -eu

cd "$(dirname "$0")/.."

export PGPASSWORD="${POSTGRES_PASSWORD:-example}"
PGUSER="${POSTGRES_USER:-postgres}"
PGDB="${POSTGRES_DB:-telemetry_lab}"

echo "等待 TimescaleDB 2.21 就绪（最多 90 秒）……"
i=0
while [ "$i" -lt 90 ]; do
  if psql -h 127.0.0.1 -U "$PGUSER" -d "$PGDB" -Atqc "SELECT 1" >/dev/null 2>&1; then
    break
  fi
  i=$((i + 1))
  if [ "$i" -eq 90 ]; then
    echo "TimescaleDB 未能在 90 秒内就绪" >&2
    exit 1
  fi
  sleep 1
done

echo "初始化 TimescaleDB 2.21 扩展、时序超表与 4 天确定性种子数据……"
psql -h 127.0.0.1 -U "$PGUSER" -d "$PGDB" -v ON_ERROR_STOP=1 <<'SQL'
SET TIME ZONE 'UTC';

CREATE EXTENSION IF NOT EXISTS timescaledb;

DROP TABLE IF EXISTS device_alerts CASCADE;
DROP TABLE IF EXISTS sensor_metrics CASCADE;
DROP TABLE IF EXISTS devices CASCADE;

CREATE TABLE devices (
  device_id TEXT PRIMARY KEY,
  site TEXT NOT NULL,
  model TEXT NOT NULL,
  tier TEXT NOT NULL
);

INSERT INTO devices (device_id, site, model, tier)
SELECT
  'dev-' || lpad(g::text, 2, '0'),
  CASE WHEN g % 2 = 0 THEN 'shanghai-dc1' ELSE 'beijing-dc2' END,
  CASE WHEN g <= 6 THEN 'RackSensor-X2' ELSE 'EdgeProbe-M1' END,
  CASE WHEN g IN (1, 2, 12) THEN 'CRITICAL' ELSE 'STANDARD' END
FROM generate_series(1, 12) AS g;

CREATE TABLE sensor_metrics (
  ts TIMESTAMPTZ NOT NULL,
  device_id TEXT NOT NULL,
  temperature_c NUMERIC(6, 2) NULL,
  power_w NUMERIC(8, 2) NULL,
  status_code INT NOT NULL,
  tags JSONB NOT NULL,
  PRIMARY KEY (device_id, ts)
);

SELECT create_hypertable(
  'sensor_metrics',
  by_range('ts', INTERVAL '1 day'),
  if_not_exists => TRUE
);

CREATE INDEX idx_metrics_device_ts_desc ON sensor_metrics (device_id, ts DESC);
CREATE INDEX idx_metrics_ts_device_desc ON sensor_metrics (ts DESC, device_id DESC);
CREATE INDEX idx_metrics_tags_gin ON sensor_metrics USING GIN (tags jsonb_path_ops);

-- 生成跨越 4 天（4 个独立 Daily Chunk）的 5 分钟采样数据；
-- 故意为 dev-01 留空 2026-10-03 01:15 ~ 01:45 的两个 15 分钟桶以验证 time_bucket_gapfill + locf + interpolate
INSERT INTO sensor_metrics (ts, device_id, temperature_c, power_w, status_code, tags)
SELECT
  ts_point,
  'dev-' || lpad(dev_num::text, 2, '0') AS device_id,
  round((21.5 + (dev_num * 0.4) + ((extract(epoch FROM ts_point)::bigint / 300) % 12) * 0.25)::numeric, 2) AS temperature_c,
  round((320.0 + (dev_num * 15.0) + ((extract(epoch FROM ts_point)::bigint / 300) % 9) * 8.5)::numeric, 2) AS power_w,
  CASE
    WHEN ((extract(epoch FROM ts_point)::bigint / 300) + dev_num) % 37 = 0 THEN 503
    WHEN ((extract(epoch FROM ts_point)::bigint / 300) + dev_num) % 53 = 0 THEN 500
    ELSE 200
  END AS status_code,
  jsonb_build_object(
    'zone', CASE WHEN dev_num % 2 = 1 THEN 'cold-aisle' ELSE 'hot-aisle' END,
    'firmware', CASE WHEN dev_num % 3 = 1 THEN 'v2.4.1' ELSE 'v2.3.8' END,
    'rack', 'R-' || lpad(((dev_num - 1) / 3 + 1)::text, 2, '0')
  ) AS tags
FROM generate_series(
  '2026-10-01 00:00:00+00'::timestamptz,
  '2026-10-04 23:55:00+00'::timestamptz,
  INTERVAL '5 minutes'
) AS ts_point
CROSS JOIN generate_series(1, 11) AS dev_num
WHERE NOT (
  dev_num = 1
  AND ts_point >= '2026-10-03 01:15:00+00'::timestamptz
  AND ts_point <  '2026-10-03 01:45:00+00'::timestamptz
);

CREATE TABLE device_alerts (
  ts TIMESTAMPTZ NOT NULL,
  device_id TEXT NOT NULL,
  severity TEXT NOT NULL,
  alert_code TEXT NOT NULL,
  detail TEXT NOT NULL,
  PRIMARY KEY (device_id, ts)
);

SELECT create_hypertable(
  'device_alerts',
  by_range('ts', INTERVAL '1 day'),
  if_not_exists => TRUE
);

CREATE INDEX idx_alerts_device_ts_desc ON device_alerts (device_id, ts DESC);

-- dev-12 为 CRITICAL 设备但故意不插入告警，验证 LEFT JOIN LATERAL 保留无告警父行
INSERT INTO device_alerts (ts, device_id, severity, alert_code, detail) VALUES
  ('2026-10-02 14:10:00+00', 'dev-01', 'WARN', 'TEMP_DRIFT', '冷通道进风温度偏高 1.8C'),
  ('2026-10-03 09:20:00+00', 'dev-01', 'HIGH', 'POWER_SPIKE', '瞬时功耗超过阈值 410W'),
  ('2026-10-04 18:05:00+00', 'dev-01', 'WARN', 'FAN_JITTER', '风扇转速波动告警'),
  ('2026-10-03 11:40:00+00', 'dev-02', 'HIGH', 'PSU_REDUNDANCY', '冗余电源 B 路切换'),
  ('2026-10-04 16:30:00+00', 'dev-02', 'INFO', 'PSU_RECOVERED', '冗余电源 B 路恢复在线'),
  ('2026-10-04 07:15:00+00', 'dev-03', 'WARN', 'PACKET_RETRY', '遥测上报重传率升高');

ANALYZE devices;
ANALYZE sensor_metrics;
ANALYZE device_alerts;
SQL

echo "TimescaleDB 2.21 种子数据与超表分块统计信息准备完成。"
