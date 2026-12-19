-- 用窗口派生表 + LEFT JOIN 替代 LATERAL 获取每位 VIP 客户最高金额前 2 笔订单（保留无订单的 Customer-004）
SELECT
  c.id AS customer_id,
  c.name AS customer_name,
  ro.id AS order_id,
  ro.total_cents,
  ro.created_at
FROM customers AS c
LEFT JOIN (
  SELECT
    id,
    customer_id,
    total_cents,
    created_at,
    ROW_NUMBER() OVER (PARTITION BY customer_id ORDER BY total_cents DESC, id DESC) AS rn
  FROM orders
  WHERE status = 'PAID'
) AS ro
  ON ro.customer_id = c.id
 AND ro.rn <= 2
WHERE c.tier = 'VIP'
ORDER BY c.id ASC, ro.total_cents DESC;
