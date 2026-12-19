-- 窗口分组 Top-2 同步计算单品占所属品类总营收百分比
SELECT
  category,
  sku,
  product_name,
  revenue_cents,
  share_pct,
  rn
FROM (
  SELECT
    category,
    sku,
    product_name,
    revenue_cents,
    ROUND(revenue_cents * 100.0 / SUM(revenue_cents) OVER (PARTITION BY category), 2) AS share_pct,
    ROW_NUMBER() OVER (PARTITION BY category ORDER BY revenue_cents DESC, sku ASC) AS rn
  FROM product_sales
) AS ranked
WHERE rn <= 2
ORDER BY category ASC, rn ASC;
