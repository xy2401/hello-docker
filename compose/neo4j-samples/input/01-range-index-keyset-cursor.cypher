// 复合 RANGE 索引 (:Order(status, created_at, order_id)) + 双键游标深分页
MATCH (o:Order)
WHERE o.status = 'PAID'
  AND (
    o.created_at < '2026-10-01T00:50:00Z'
    OR (o.created_at = '2026-10-01T00:50:00Z' AND o.order_id < 'ORD-0009')
  )
RETURN
  o.order_id AS order_id,
  o.customer_id AS customer_id,
  o.amount AS amount,
  o.created_at AS created_at,
  coalesce(o.coupon_code, '(未绑定优惠码)') AS coupon_label
ORDER BY o.created_at DESC, o.order_id DESC
LIMIT 5;
