-- 验证 Oracle 空串 '' 等价 NULL、DECODE 空值安全相等与 OR 复合游标索引深分页
SELECT
  o.id,
  o.customer_id,
  o.status,
  o.coupon_code,
  CASE WHEN '' IS NULL THEN 'YES' ELSE 'NO' END AS empty_str_is_null,
  o.total_cents,
  TO_CHAR(o.created_at, 'YYYY-MM-DD HH24:MI:SS') AS created_at_utc
FROM orders o
WHERE o.status = 'PAID'
  AND DECODE(o.coupon_code, '', 1, 0) = 1
  AND (
    o.created_at < TIMESTAMP '2026-10-01 07:00:00'
    OR (o.created_at = TIMESTAMP '2026-10-01 07:00:00' AND o.id < 840)
  )
ORDER BY o.created_at DESC, o.id DESC
OFFSET 0 ROWS FETCH NEXT 6 ROWS ONLY;
