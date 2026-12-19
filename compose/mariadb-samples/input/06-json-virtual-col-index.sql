-- 通过 JSON_VALUE 虚拟生成列索引 idx_orders_channel 高效过滤 JSON 属性
SELECT
  id,
  customer_id,
  channel_virtual AS channel,
  JSON_VALUE(payload, '$.region') AS region,
  total_cents
FROM orders
WHERE channel_virtual = 'enterprise_api'
ORDER BY id ASC
LIMIT 6;
