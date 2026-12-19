-- 计算窗口品类营收占比并用 QUALIFY 直接筛选各品类前 2 名
SELECT
  category,
  sku,
  revenue_cents,
  round(revenue_cents * 100.0 / sum(revenue_cents) OVER (PARTITION BY category), 2) AS category_share_pct
FROM product_metrics
QUALIFY ROW_NUMBER() OVER (PARTITION BY category ORDER BY revenue_cents DESC, sku ASC) <= 2
ORDER BY category ASC, revenue_cents DESC;
