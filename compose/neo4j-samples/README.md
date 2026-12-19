# Neo4j 2025.08 Cypher 图查询、路径遍历与 PROFILE 剖析示例

本目录使用官方 `neo4j:2025.08.0-community` 容器实测 8 类 Cypher 5 / 2025 图查询（复合 `RANGE` 索引游标深分页、`UNWIND` 时间轴空桶补零、显式变量作用域 `CALL (c) { ... LIMIT 2 }` 横向关联、有界变长路径 `*1..4` 防环依赖遍历、`shortestPath` 最短调用链、品类分组 Top-2、`TEXT INDEX` 加速 `CONTAINS` 子串检索以及分步 `MERGE` 幂等更新），并通过 HTTP Query API v2 采集 `PROFILE` 算子树（含 `DB Hits` 与 `Memory (Bytes)`）。

## 复现步骤

```bash
docker compose up -d
docker exec -u root hello-docker-neo4j bash /workspace/scripts/seed.sh
docker exec -u root hello-docker-neo4j bash /workspace/scripts/run.sh
docker exec -u root hello-docker-neo4j chown -R "$(id -u):$(id -g)" /workspace/output
node scripts/summarize.mjs
docker compose down -v
```
