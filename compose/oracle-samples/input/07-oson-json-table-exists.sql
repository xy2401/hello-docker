-- 原生二进制 JSON (OSON) 列：JSON_VALUE 提取 + LEFT OUTER JOIN JSON_TABLE 保留空数组订单
SELECT
  o.id AS order_id,
  JSON_VALUE(o.payload, '$.channel') AS channel,
  o.total_cents,
  jt.sku,
  jt.qty,
  jt.unit_cents
FROM orders o
LEFT OUTER JOIN JSON_TABLE(
  o.payload, '$.items[*]'
  COLUMNS (
    sku VARCHAR2(32) PATH '$.sku',
    qty NUMBER(10) PATH '$.qty',
    unit_cents NUMBER(10) PATH '$.unit_cents'
  )
) jt ON 1 = 1
WHERE o.id IN (1, 15, 30)
ORDER BY o.id ASC, jt.sku ASC NULLS LAST;
