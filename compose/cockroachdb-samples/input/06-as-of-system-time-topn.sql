-- 顶层 SELECT FROM 子句附加 AS OF SYSTEM TIME '-1s' 执行免锁历史 MVCC 快照读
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
AS OF SYSTEM TIME '-1s'
WHERE rn <= 2
ORDER BY category ASC, rn ASC;
