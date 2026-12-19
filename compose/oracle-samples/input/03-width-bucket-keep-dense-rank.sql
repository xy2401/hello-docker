-- WIDTH_BUCKET 等宽分档 + KEEP (DENSE_RANK FIRST) 单趟提取各档最高金额订单 ID
SELECT
  WIDTH_BUCKET(total_cents, 0, 80000, 4) AS price_bucket,
  COUNT(*) AS order_count,
  ROUND(AVG(total_cents), 0) AS avg_cents,
  MAX(total_cents) AS max_cents,
  MAX(id) KEEP (DENSE_RANK FIRST ORDER BY total_cents DESC, id DESC) AS top_order_id
FROM orders
WHERE status = 'PAID'
GROUP BY WIDTH_BUCKET(total_cents, 0, 80000, 4)
ORDER BY price_bucket;
