-- width_bucket 自定义单调边界数组统计订单金额分布
SELECT
  width_bucket(total_cents, ARRAY[0, 5000, 15000, 30000, 100000]) AS price_tier,
  COUNT(*) AS order_count,
  MIN(total_cents) AS min_cents,
  MAX(total_cents) AS max_cents,
  ROUND(AVG(total_cents)::numeric, 0) AS avg_cents
FROM orders
WHERE status = 'PAID'
GROUP BY price_tier
ORDER BY price_tier;
