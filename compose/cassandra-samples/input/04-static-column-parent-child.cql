-- STATIC 静态列单趟读取客户头部属性与最新 3 笔订单时间线（宽表反范式替代 JOIN）
SELECT customer_id, customer_name, customer_tier, created_at, order_id, amount, status
FROM shop_lab.customer_order_timeline
WHERE customer_id = 'CUST-01'
LIMIT 3;
