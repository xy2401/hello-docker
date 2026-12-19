-- SQLite 3.39+ 原生 FULL OUTER JOIN 双向流水对账
SELECT
  COALESCE(l.order_ref, g.order_ref) AS order_ref,
  l.amount_cents AS local_cents,
  g.amount_cents AS gateway_cents,
  CASE
    WHEN l.order_ref IS NULL THEN 'GATEWAY_ONLY'
    WHEN g.order_ref IS NULL THEN 'LOCAL_ONLY'
    WHEN l.amount_cents <> g.amount_cents THEN 'AMOUNT_MISMATCH'
    ELSE 'MATCHED'
  END AS reconcile_status
FROM ledger_local AS l
FULL OUTER JOIN ledger_gateway AS g ON l.order_ref = g.order_ref
ORDER BY order_ref;
