-- OUTER APPLY 横向取每位 VIP 客户金额最高前 2 笔已付订单（保留无订单的 Customer-004）
SELECT
  c.id AS customer_id,
  c.name AS customer_name,
  top_o.id AS order_id,
  top_o.total_cents,
  CONVERT(VARCHAR(19), top_o.created_at, 120) AS order_time
FROM dbo.customers AS c
OUTER APPLY (
  SELECT TOP (2) o.id, o.total_cents, o.created_at
  FROM dbo.orders AS o
  WHERE o.customer_id = c.id
    AND o.status = 'PAID'
  ORDER BY o.total_cents DESC, o.id DESC
) AS top_o
WHERE c.tier = 'VIP'
ORDER BY c.id ASC, top_o.total_cents DESC;
