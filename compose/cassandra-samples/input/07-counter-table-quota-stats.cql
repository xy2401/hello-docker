-- 读取专用 COUNTER 计数表中的网关路由调用量与限流拦截累计值
SELECT tenant_id, route, allowed_calls, throttled_calls
FROM shop_lab.api_gateway_counters
WHERE tenant_id = 'cn-east';
