-- QUALIFY 无需外层子查询一步筛选各品类营收 Top-2
SELECT
  category,
  sku,
  product_name,
  revenue_cents,
  ROW_NUMBER() OVER (PARTITION BY category ORDER BY revenue_cents DESC, sku ASC) AS rn
FROM product_sales
QUALIFY rn <= 2
ORDER BY category ASC, rn ASC;
