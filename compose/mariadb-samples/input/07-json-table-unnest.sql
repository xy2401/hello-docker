-- LEFT JOIN JSON_TABLE 展开 JSON 订单明细并保留空数组订单父行
SELECT
  o.id AS order_id,
  o.total_cents,
  jt.sku,
  jt.qty,
  jt.unit_cents
FROM orders AS o
LEFT JOIN JSON_TABLE(
  o.payload, '$.items[*]'
  COLUMNS (
    sku VARCHAR(32) PATH '$.sku',
    qty INT PATH '$.qty',
    unit_cents INT PATH '$.unit_cents'
  )
) AS jt ON TRUE
WHERE o.id IN (1, 15, 30)
ORDER BY o.id ASC, jt.sku ASC;
