-- CockroachDB 升序默认 NULLS FIRST（与单机 PG 相反），显式加 NULLS LAST 将未发货订单置底
SELECT
  id,
  status,
  to_char(shipped_at, 'YYYY-MM-DD HH24:MI:SS') AS shipped_at_utc,
  total_cents
FROM orders
WHERE id BETWEEN 1 AND 8
ORDER BY shipped_at ASC NULLS LAST, id ASC;
