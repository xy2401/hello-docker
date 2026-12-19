-- LEFT JOIN LATERAL UNNEST 展开嵌套 STRUCT[] 并保留空明细订单父行（id = 15）
SELECT
  o.id AS order_id,
  o.total_cents,
  u.item.sku AS sku,
  u.item.qty AS qty,
  u.item.unit_cents AS unit_cents
FROM orders AS o
LEFT JOIN LATERAL UNNEST(o.items) AS u(item) ON TRUE
WHERE o.id IN (1, 15, 30)
ORDER BY o.id ASC, sku ASC NULLS LAST;
