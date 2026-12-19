-- 布尔前缀表达式模拟升序 NULLS LAST（未发货 NULL 稳定排在已发货之后）
SELECT id, status, shipped_at, total_cents
FROM orders
WHERE id BETWEEN 1 AND 8
ORDER BY (shipped_at IS NULL) ASC, shipped_at ASC, id ASC;
