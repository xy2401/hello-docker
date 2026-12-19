-- <=> 空值安全过滤 + 分布式复合索引行值游标深分页
SELECT id, customer_id, status, coupon_code, total_cents, created_at
FROM orders
WHERE status = 'PAID'
  AND coupon_code <=> NULL
  AND (created_at, id) < ('2026-10-01 07:00:00', 840)
ORDER BY created_at DESC, id DESC
LIMIT 6;
