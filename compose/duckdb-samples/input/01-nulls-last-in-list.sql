-- 验证 DuckDB 降序（DESC）同样默认 NULLS LAST，并对照 SQL IN (...) 与 LIST IN [...] 的三值逻辑
SELECT
  id,
  status,
  strftime(shipped_at, '%Y-%m-%d %H:%M:%S') AS shipped_at,
  total_cents,
  (1 IN (0, NULL)) AS sql_in_tuple_with_null,
  (1 IN [0, NULL]) AS duckdb_in_list_with_null
FROM orders
WHERE status = 'PAID'
  AND (created_at, id) <= (TIMESTAMP '2026-10-01 00:04:30', 9)
ORDER BY orders.shipped_at DESC, id DESC
LIMIT 6;
