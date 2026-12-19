-- ->> 提取标量 JSON 属性 + json_each 约束数组内同一元素同时满足双条件
SELECT
  o.id AS order_id,
  o.payload->>'$.channel' AS channel,
  o.total_cents,
  o.payload->>'$.items' AS items_json
FROM orders AS o
WHERE EXISTS (
  SELECT 1
  FROM json_each(o.payload, '$.items') AS je
  WHERE CAST(je.value->>'$.qty' AS INTEGER) >= 4
    AND CAST(je.value->>'$.unit_cents' AS INTEGER) < 3000
)
ORDER BY o.id ASC
LIMIT 6;
