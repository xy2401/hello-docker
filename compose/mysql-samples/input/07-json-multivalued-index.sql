-- MEMBER OF 命中 InnoDB JSON 多值索引，并用 LEFT JOIN JSON_TABLE 展开明细行
SELECT
  o.id AS order_id,
  o.total_cents,
  jt.sku,
  jt.qty,
  jt.unit_cents
FROM orders AS o
LEFT JOIN JSON_TABLE(
  o.items, '$[*]'
  COLUMNS (
    sku VARCHAR(32) PATH '$.sku',
    qty INT PATH '$.qty',
    unit_cents INT PATH '$.unit_cents'
  )
) AS jt ON TRUE
WHERE 'flash_sale' MEMBER OF (o.tags->'$')
ORDER BY o.id ASC, jt.sku ASC
LIMIT 8;
