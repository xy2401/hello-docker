-- PostgreSQL 18：幂等 Upsert 并通过 RETURNING OLD / NEW 同时返回变更前后的库存值
INSERT INTO inventory (sku, warehouse, stock, updated_at)
VALUES
  ('SKU-KB-01', 'CN-EAST', 25, TIMESTAMPTZ '2026-10-01 09:30:00+00'),
  ('SKU-NEW-99', 'CN-EAST', 40, TIMESTAMPTZ '2026-10-01 09:30:00+00')
ON CONFLICT (sku) DO UPDATE
SET stock = inventory.stock + EXCLUDED.stock,
    updated_at = EXCLUDED.updated_at
RETURNING
  sku,
  warehouse,
  OLD.stock AS prev_stock,
  NEW.stock AS curr_stock,
  updated_at;
