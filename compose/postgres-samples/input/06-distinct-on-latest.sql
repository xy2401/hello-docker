-- DISTINCT ON 获取每个微服务最新的一条健康心跳记录
SELECT DISTINCT ON (service)
  service,
  instance_id,
  cpu_pct,
  mem_mb,
  reported_at
FROM service_heartbeats
ORDER BY service ASC, reported_at DESC, id DESC;
