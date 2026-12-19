// Cypher 2025 显式变量作用域 CALL (c) 横向关联每位 VIP 客户金额最高前 2 笔已付订单
MATCH (c:Customer)
WHERE c.tier = 'vip'
CALL (c) {
  MATCH (c)-[:PLACED]->(o:Order)
  WHERE o.status = 'PAID'
  RETURN o
  ORDER BY o.amount DESC, o.order_id ASC
  LIMIT 2
}
RETURN
  c.customer_id AS customer_id,
  c.name AS customer_name,
  o.order_id AS order_id,
  o.amount AS amount,
  o.created_at AS created_at
ORDER BY customer_id ASC, amount DESC;
