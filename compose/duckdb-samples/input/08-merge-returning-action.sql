-- MERGE INTO 批量同步库存并 RETURNING merge_action 审计每行实际动作
MERGE INTO inventory AS t
USING (
  SELECT * FROM (
    VALUES
      ('SKU-OLAP-01', 40, TIMESTAMP '2026-10-01 10:30:00'),
      ('SKU-OLAP-09', 25, TIMESTAMP '2026-10-01 10:30:00')
  ) AS v(sku, delta_stock, synced_at)
) AS s
ON t.sku = s.sku
WHEN MATCHED THEN
  UPDATE SET
    stock = t.stock + s.delta_stock,
    updated_at = s.synced_at
WHEN NOT MATCHED THEN
  INSERT (sku, stock, updated_at)
  VALUES (s.sku, s.delta_stock, s.synced_at)
RETURNING merge_action, t.sku, t.stock, strftime(t.updated_at, '%Y-%m-%d %H:%M:%S') AS updated_at;
