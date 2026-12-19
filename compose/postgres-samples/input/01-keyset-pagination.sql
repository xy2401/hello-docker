-- 行值游标深分页 + IS NOT DISTINCT FROM 空值安全相等
SELECT id, customer_id, status, coupon_code, total_cents, created_at
FROM orders
WHERE status = 'PAID'
  AND coupon_code IS NOT DISTINCT FROM NULL
  AND (created_at, id) < (TIMESTAMPTZ '2026-10-01 08:00:00+00', 850::bigint)
ORDER BY created_at DESC, id DESC
LIMIT 6;
