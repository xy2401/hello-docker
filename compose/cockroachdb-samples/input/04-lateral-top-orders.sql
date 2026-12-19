-- LEFT JOIN LATERAL 横向取每位 VIP 客户金额最高前 2 笔已付订单（保留无订单的 Customer-004）
SELECT
  c.id AS customer_id,
  c.name AS customer_name,
  o.id AS order_id,
  o.total_cents,
  to_char(o.created_at, 'YYYY-MM-DD HH24:MI:SS') AS order_time
FROM customers AS c
LEFT JOIN LATERAL (
  SELECT id, total_cents, created_at
  FROM orders AS ord
  WHERE ord.customer_id = c.id
    AND ord.status = 'PAID'
  ORDER BY ord.total_cents DESC, ord.id DESC
  LIMIT 2
) AS o ON TRUE
WHERE c.tier = 'VIP'
ORDER BY c.id ASC, o.total_cents DESC NULLS LAST;
