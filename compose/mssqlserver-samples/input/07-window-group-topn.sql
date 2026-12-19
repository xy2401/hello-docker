-- CTE + ROW_NUMBER() OVER (PARTITION BY ...) 命中复合索引求分组 Top-2
WITH ranked AS (
  SELECT
    category,
    sku,
    product_name,
    revenue_cents,
    ROW_NUMBER() OVER (PARTITION BY category ORDER BY revenue_cents DESC, sku ASC) AS rn
  FROM dbo.product_sales
)
SELECT category, sku, product_name, revenue_cents, rn
FROM ranked
WHERE rn <= 2
ORDER BY category ASC, rn ASC;
