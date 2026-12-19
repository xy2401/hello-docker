-- 去重安全的 MERGE INTO 幂等同步（不修改 ON 列防 ORA-38104）并配合 JSON_TRANSFORM 原地局部更新 OSON
MERGE INTO inventory tgt
USING (
  SELECT 'SKU-ORA-01' AS sku, 30 AS delta_stock, 'BATCH-20261001-A' AS batch_no FROM dual
  UNION ALL
  SELECT 'SKU-ORA-09' AS sku, 25 AS delta_stock, 'BATCH-20261001-A' AS batch_no FROM dual
) src
ON (tgt.sku = src.sku)
WHEN MATCHED THEN
  UPDATE SET
    tgt.stock = tgt.stock + src.delta_stock,
    tgt.meta = JSON_TRANSFORM(tgt.meta, SET '$.last_batch' = src.batch_no),
    tgt.updated_at = TIMESTAMP '2026-10-01 10:30:00'
WHEN NOT MATCHED THEN
  INSERT (sku, stock, meta, updated_at)
  VALUES (
    src.sku,
    src.delta_stock,
    JSON_OBJECT('warehouse' VALUE 'cn-sh-1', 'last_batch' VALUE src.batch_no RETURNING JSON),
    TIMESTAMP '2026-10-01 10:30:00'
  );
