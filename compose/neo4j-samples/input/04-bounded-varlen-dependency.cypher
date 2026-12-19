// 有界变长路径 *1..4 遍历下游微服务依赖（关系唯一性天然阻断循环引用）
MATCH p = (root:Service {service_id: 'svc-api-gateway'})-[:DEPENDS_ON*1..4]->(dep:Service)
WHERE dep <> root
WITH
  dep,
  length(p) AS hops,
  [n IN nodes(p) | n.service_id] AS chain
ORDER BY hops ASC, chain ASC
WITH
  dep,
  min(hops) AS min_hops,
  collect(chain)[0] AS shortest_chain,
  count(*) AS distinct_paths
RETURN
  dep.service_id AS downstream_service,
  dep.tier AS service_tier,
  min_hops,
  distinct_paths,
  shortest_chain
ORDER BY min_hops ASC, downstream_service ASC;
