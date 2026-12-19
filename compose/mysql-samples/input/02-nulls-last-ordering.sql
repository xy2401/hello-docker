-- 升序排序时通过 (shipped_at IS NULL) 模拟 NULLS LAST，将未发货订单排在末尾
SELECT id, customer_id, status, shipped_at, total_cents
FROM orders
WHERE customer_id IN (1, 2)
ORDER BY (shipped_at IS NULL) ASC, shipped_at ASC, id ASC
LIMIT 8;
