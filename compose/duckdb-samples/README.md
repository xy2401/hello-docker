# DuckDB 向量化分析查询与 EXPLAIN ANALYZE 示例

本目录基于锁定的 `debian:bookworm-slim` 官方容器下载并校验官方 `duckdb` CLI（`v2.0.1` SHA-256 锁定），实测 `ASOF LEFT JOIN`、`QUALIFY`、`IGNORE NULLS`、`STRUCT[]` 列表高阶函数及 `MERGE ... RETURNING merge_action` 等 8 类查询，并采集完整的 `EXPLAIN ANALYZE` 向量化算子树。

## 复现步骤

```bash
docker compose up -d
docker exec hello-docker-duckdb bash /workspace/scripts/seed.sh
docker exec hello-docker-duckdb bash /workspace/scripts/run.sh
node scripts/summarize.mjs
docker compose down -v
```
