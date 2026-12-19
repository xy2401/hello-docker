-- 命中 INVERTED INDEX 倒排索引加速 JSONB 嵌套对象与标签数组包含过滤
SELECT
  id,
  customer_id,
  payload->>'channel' AS channel,
  payload->'tags' AS tags,
  total_cents
FROM orders
WHERE payload @> '{"channel": "enterprise_api", "tags": ["flash_sale"]}'::jsonb
ORDER BY id ASC
LIMIT 6;
