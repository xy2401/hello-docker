-- 设备维表 LEFT JOIN LATERAL 告警超表取每台核心设备最近 2 条告警（保留无告警的 dev-12）
SELECT
  d.device_id,
  d.site,
  d.model,
  a.ts AS alert_ts,
  a.severity,
  a.alert_code
FROM devices AS d
LEFT JOIN LATERAL (
  SELECT ts, severity, alert_code
  FROM device_alerts AS al
  WHERE al.device_id = d.device_id
  ORDER BY al.ts DESC
  LIMIT 2
) AS a ON TRUE
WHERE d.tier = 'CRITICAL'
ORDER BY d.device_id ASC, a.ts DESC NULLS LAST;
