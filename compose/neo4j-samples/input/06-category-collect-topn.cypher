// 品类分组 Top-2：在 CALL (cat) 内使用 TopK 堆限界排序，避免全量 collect 后切片
MATCH (cat:Category)
CALL (cat) {
  MATCH (prod:Product)-[:IN_CATEGORY]->(cat)
  RETURN prod
  ORDER BY prod.revenue DESC, prod.sku ASC
  LIMIT 2
}
RETURN
  cat.code AS category,
  prod.sku AS sku,
  prod.title AS title,
  prod.revenue AS revenue
ORDER BY category ASC, revenue DESC;
