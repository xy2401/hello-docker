-- 并发安全 MERGE WITH (HOLDLOCK) 防竞态双插，并用 OUTPUT 返回动作与新旧库存对照
MERGE INTO dbo.inventory WITH (HOLDLOCK) AS t
USING (
  VALUES
    ('SKU-ENT-01', 35, CAST('2026-10-01T10:30:00' AS DATETIME2(0))),
    ('SKU-ENT-09', 20, CAST('2026-10-01T10:30:00' AS DATETIME2(0)))
) AS s (sku, delta_stock, synced_at)
ON t.sku = s.sku
WHEN MATCHED THEN
  UPDATE SET
    t.stock = t.stock + s.delta_stock,
    t.updated_at = s.synced_at
WHEN NOT MATCHED BY TARGET THEN
  INSERT (sku, stock, updated_at)
  VALUES (s.sku, s.delta_stock, s.synced_at)
OUTPUT
  $action AS merge_action,
  INSERTED.sku AS sku,
  DELETED.stock AS prev_stock,
  INSERTED.stock AS new_stock,
  CONVERT(VARCHAR(19), INSERTED.updated_at, 120) AS updated_at;
