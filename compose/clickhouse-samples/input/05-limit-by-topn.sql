-- LIMIT 2 BY category 零子查询求每个品类营收前 2 的商品
SELECT
  category,
  sku,
  product_name,
  revenue_cents
FROM product_metrics
ORDER BY category ASC, revenue_cents DESC, sku ASC
LIMIT 2 BY category;
