-- countIf 组合子 + uniq HLL 近似去重 + WITH FILL 原生空桶补 0
SELECT
  toStartOfInterval(ts, INTERVAL 15 MINUTE, 'UTC') AS bucket,
  count() AS total_requests,
  countIf(http_status >= 500) AS error_5xx,
  uniq(user_id) AS approx_uv
FROM span_logs
WHERE service = 'payment'
  AND ts >= toDateTime('2026-10-01 00:00:00', 'UTC')
  AND ts <  toDateTime('2026-10-01 02:00:00', 'UTC')
GROUP BY bucket
ORDER BY bucket ASC
  WITH FILL
  FROM toDateTime('2026-10-01 00:00:00', 'UTC')
  TO   toDateTime('2026-10-01 02:00:00', 'UTC')
  STEP toIntervalMinute(15)
  INTERPOLATE (total_requests AS 0, error_5xx AS 0, approx_uv AS 0);
