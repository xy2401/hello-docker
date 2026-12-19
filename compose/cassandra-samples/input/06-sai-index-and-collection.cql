-- Cassandra 5.0 SAI (Storage-Attached Indexing) 单分区内联合过滤 status 与 SET CONTAINS
SELECT tenant_id, created_at, order_id, customer_id, amount, tags
FROM shop_lab.orders_by_tenant
WHERE tenant_id = 'cn-east'
  AND status = 'PAID'
  AND tags CONTAINS 'annual';
