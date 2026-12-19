// TEXT INDEX 加速 CONTAINS 子串匹配（命中 NodeIndexContainsScan 而非全标签扫描）
MATCH (prod:Product)
WHERE prod.title CONTAINS 'Distributed'
RETURN
  prod.sku AS sku,
  prod.title AS title,
  prod.revenue AS revenue
ORDER BY prod.revenue DESC, prod.sku ASC;
