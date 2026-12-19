# CockroachDB 25.2 分布式强一致 SQL 与 EXPLAIN ANALYZE 示例

本目录使用官方 `cockroachdb/cockroach:v25.2.0` 单节点集群实测 8 类 CockroachDB 查询（含 `STORING` 覆盖索引免回表游标、`AS OF SYSTEM TIME` 历史快照免锁读、`JSONB INVERTED INDEX` 倒排检索与原生 `UPSERT ... RETURNING`），并采集含 `KV time`、`rows decoded` 与 `spans` 的 `EXPLAIN ANALYZE` 树状执行计划。

## 复现步骤

```bash
docker compose up -d
docker exec hello-docker-cockroachdb bash /workspace/scripts/seed.sh
docker exec hello-docker-cockroachdb bash /workspace/scripts/run.sh
node scripts/summarize.mjs
docker compose down -v
```
