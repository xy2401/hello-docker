-- JSON_VALUE 提取标量 + OPENJSON WITH 强类型校验数组同一元素多条件匹配
SELECT TOP (6)
  o.id AS order_id,
  JSON_VALUE(o.payload, '$.channel') AS channel,
  o.total_cents,
  JSON_QUERY(o.payload, '$.items') AS items_json
FROM dbo.orders AS o
WHERE EXISTS (
  SELECT 1
  FROM OPENJSON(o.payload, '$.items')
  WITH (
    sku VARCHAR(32) '$.sku',
    qty INT '$.qty',
    unit_cents INT '$.unit_cents'
  ) AS item
  WHERE item.qty >= 4
    AND item.unit_cents < 3000
)
ORDER BY o.id ASC;
