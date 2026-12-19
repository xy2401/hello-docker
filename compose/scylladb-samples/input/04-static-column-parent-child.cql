-- STATIC 静态列单次读取客户头部信息与最新 3 笔订单明细
SELECT customer_id, customer_name, customer_tier, created_at, order_id, amount, status
FROM shop_lab.customer_order_timeline
WHERE customer_id = 'CUST-01'
LIMIT 3;
