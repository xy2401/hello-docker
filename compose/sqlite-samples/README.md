# SQLite 3 常用查询与 EXPLAIN QUERY PLAN 示例

本目录基于锁定的 `debian:bookworm-slim` 官方容器运行 `sqlite3 -json`，实测 8 类 SQLite 核心查询（含 `IS NOT DISTINCT FROM`、`FULL OUTER JOIN`、`json_each`、`ON CONFLICT ... RETURNING` 及 `FTS5 trigram` 中文全文检索）并采集 `EXPLAIN QUERY PLAN` 查询计划树。

## 复现步骤

```bash
docker compose up -d
docker exec hello-docker-sqlite bash /workspace/scripts/seed.sh
docker exec hello-docker-sqlite bash /workspace/scripts/run.sh
node scripts/summarize.mjs
docker compose down -v
```
