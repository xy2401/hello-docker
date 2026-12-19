-- 命中 JSON 多值索引 idx_orders_tags_mv 加速数组标签过滤并提取嵌套属性
SELECT
  id,
  customer_id,
  meta->>'$.channel' AS channel,
  tags,
  total_cents
FROM orders
WHERE 'flash_sale' MEMBER OF (tags)
ORDER BY id ASC
LIMIT 6;
