-- LEFT JOIN LATERAL 为每位 VIP 客户取金额最高的前 2 笔已支付订单（保留无订单 VIP 客户）
SELECT
  c.id AS customer_id,
  c.name AS customer_name,
  top_o.id AS order_id,
  top_o.total_cents,
  top_o.created_at
FROM customers AS c
LEFT JOIN LATERAL (
  SELECT o.id, o.total_cents, o.created_at
  FROM orders AS o
  WHERE o.customer_id = c.id AND o.status = 'PAID'
  ORDER BY o.total_cents DESC, o.id DESC
  LIMIT 2
) AS top_o ON TRUE
WHERE c.tier = 'VIP'
ORDER BY c.id ASC, top_o.total_cents DESC NULLS LAST;
