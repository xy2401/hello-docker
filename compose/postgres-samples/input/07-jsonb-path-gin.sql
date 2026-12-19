-- 使用 @? 操作符约束同一个订单明细元素同时满足 qty >= 3 且 unit_cents <= 4000，命中 jsonb_path_ops GIN 索引
SELECT
  id,
  customer_id,
  total_cents,
  payload->>'channel' AS channel,
  jsonb_array_length(payload->'items') AS item_kinds
FROM orders
WHERE payload @? '$.items[*] ? (@.qty >= 3 && @.unit_cents <= 4000)'
ORDER BY id ASC
LIMIT 8;
