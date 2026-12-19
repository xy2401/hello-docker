-- 单分区键锚定 + 复合聚簇键元组游标深分页（零 ALLOW FILTERING）
SELECT tenant_id, created_at, order_id, customer_id, status, amount
FROM shop_lab.orders_by_tenant
WHERE tenant_id = 'cn-east'
  AND (created_at, order_id) < ('2026-10-01 00:50:00+0000', 'ORD-0009')
LIMIT 4;
