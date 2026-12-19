-- SQL Server 2022 IS NOT DISTINCT FROM + OR 展开复合游标触发多区间 Index Seek
SELECT
  id,
  customer_id,
  status,
  coupon_code,
  total_cents,
  CONVERT(VARCHAR(19), created_at, 120) AS created_at
FROM dbo.orders
WHERE status = 'PAID'
  AND coupon_code IS NOT DISTINCT FROM NULL
  AND (
    created_at < '2026-10-01T07:00:00'
    OR (created_at = '2026-10-01T07:00:00' AND id < 840)
  )
ORDER BY created_at DESC, id DESC
OFFSET 0 ROWS FETCH NEXT 6 ROWS ONLY;
