-- Oracle AI Database 26ai 原生 QUALIFY 子句免子查询求各品类营收 Top-2
SELECT
  category,
  sku,
  product_name,
  revenue_cents,
  ROW_NUMBER() OVER (PARTITION BY category ORDER BY revenue_cents DESC, sku ASC) AS rn
FROM product_sales
QUALIFY ROW_NUMBER() OVER (PARTITION BY category ORDER BY revenue_cents DESC, sku ASC) <= 2
ORDER BY category ASC, rn ASC;
