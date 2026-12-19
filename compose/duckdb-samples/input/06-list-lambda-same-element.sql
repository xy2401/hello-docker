-- DuckDB 2.0 新版 lambda x: ... 语法（避免 -> 与 JSON 提取符冲突）在 STRUCT[] 上做同元素复合过滤
SELECT
  id AS order_id,
  channel,
  total_cents,
  list_filter(items, lambda x: x.qty >= 4 AND x.unit_cents < 3500) AS matched_bulk_items
FROM orders
WHERE len(list_filter(items, lambda x: x.qty >= 4 AND x.unit_cents < 3500)) > 0
ORDER BY id ASC
LIMIT 6;
