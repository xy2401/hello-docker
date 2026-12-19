-- 预排序聚簇表 + PER PARTITION LIMIT 2 取每个品类销售额前 2 名商品
SELECT category, revenue, sku, title
FROM shop_lab.top_products_by_category
WHERE category IN ('database', 'observability', 'security')
PER PARTITION LIMIT 2;
