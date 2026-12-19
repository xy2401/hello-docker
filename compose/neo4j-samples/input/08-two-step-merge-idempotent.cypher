// 分步 MERGE：先分别锁定具备唯一约束的两端节点，再 MERGE 中间关系并原子累加续费次数
MERGE (c:Customer {customer_id: 'CUST-01'})
MERGE (p:Product {sku: 'PRD-DB-01'})
MERGE (c)-[r:SUBSCRIBED {plan_year: 2026}]->(p)
ON CREATE SET
  r.renew_count = 1,
  r.updated_at = '2026-10-01T01:05:00Z'
ON MATCH SET
  r.renew_count = r.renew_count + 1,
  r.updated_at = '2026-10-01T01:05:00Z'
RETURN
  c.customer_id AS customer_id,
  p.sku AS sku,
  r.plan_year AS plan_year,
  r.renew_count AS renew_count,
  r.updated_at AS updated_at;
