// shortestPath 双向 BFS 求解结账服务到账本数据库的最短调用链与累计 P99 预算
MATCH p = shortestPath(
  (src:Service {service_id: 'svc-checkout'})-[:DEPENDS_ON*..6]->(dst:Service {service_id: 'svc-ledger-db'})
)
RETURN
  length(p) AS hop_count,
  [n IN nodes(p) | n.service_id] AS route_nodes,
  reduce(total = 0, r IN relationships(p) | total + r.p99_ms) AS cumulative_p99_ms;
