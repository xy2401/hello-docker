-- ROW_NUMBER 分组 Top-2 + 显式声明 UNBOUNDED FOLLOWING 取组内最低营收对照
SELECT
  category,
  sku,
  product_name,
  revenue_cents,
  lowest_sku_in_category,
  rn
FROM (
  SELECT
    category,
    sku,
    product_name,
    revenue_cents,
    ROW_NUMBER() OVER (PARTITION BY category ORDER BY revenue_cents DESC, sku ASC) AS rn,
    LAST_VALUE(sku) OVER (
      PARTITION BY category
      ORDER BY revenue_cents DESC, sku ASC
      ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING
    ) AS lowest_sku_in_category
  FROM product_sales
)
WHERE rn <= 2
ORDER BY category ASC, rn ASC;
