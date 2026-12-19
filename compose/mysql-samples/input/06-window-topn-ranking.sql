-- ROW_NUMBER() 窗口函数派生表求各品类销售额最高的前 2 款商品
SELECT category, sku, product_name, revenue_cents, rn
FROM (
  SELECT
    category,
    sku,
    product_name,
    revenue_cents,
    ROW_NUMBER() OVER (PARTITION BY category ORDER BY revenue_cents DESC, sku ASC) AS rn
  FROM product_sales
) AS ranked
WHERE rn <= 2
ORDER BY category ASC, rn ASC;
