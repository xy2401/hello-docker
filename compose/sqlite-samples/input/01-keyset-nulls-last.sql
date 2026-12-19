-- IS NOT DISTINCT FROM 空值安全过滤 + 行值游标深分页命中复合索引 idx_orders_cursor
SELECT id, customer_id, status, coupon_code, total_cents, updated_at
FROM orders
WHERE status = 'PAID'
  AND coupon_code IS NOT DISTINCT FROM NULL
  AND (updated_at, id) < ('2026-10-01 06:00:00', 720)
ORDER BY updated_at DESC, id DESC
LIMIT 6;
