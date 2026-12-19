-- 命中 STORING 覆盖索引 idx_orders_cursor 实现零回表 RPC 行值游标深分页
SELECT
  id,
  customer_id,
  status,
  coupon_code,
  total_cents,
  to_char(created_at, 'YYYY-MM-DD HH24:MI:SS') AS created_at_utc
FROM orders
WHERE status = 'PAID'
  AND coupon_code IS NOT DISTINCT FROM NULL
  AND (created_at, id) < ('2026-10-01 07:00:00+00'::timestamptz, 840)
ORDER BY created_at DESC, id DESC
LIMIT 6;
