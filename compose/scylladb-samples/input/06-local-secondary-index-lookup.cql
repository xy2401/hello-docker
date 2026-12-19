-- ScyllaDB 本地二级索引 ((tenant_id), status) 在单分区单 Shard 内精准定位异常订单
SELECT tenant_id, status, created_at, order_id, customer_id, amount
FROM shop_lab.orders_by_tenant
WHERE tenant_id = 'cn-east'
  AND status = 'FAILED';
