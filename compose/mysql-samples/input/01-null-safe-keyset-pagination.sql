-- <=> 空值安全比较 + 复合索引最左前缀行值游标深分页
SELECT id, customer_id, status, coupon_code, total_cents, created_at
FROM orders
WHERE status = 'PAID'
  AND coupon_code <=> NULL
  AND (created_at, id) < ('2026-10-01 08:00:00', 850)
ORDER BY created_at DESC, id DESC
LIMIT 6;
