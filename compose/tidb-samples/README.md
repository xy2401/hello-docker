# TiDB 8.5 分布式 SQL 查询与 EXPLAIN ANALYZE 示例

本目录使用官方 `pingcap/tidb:v8.5.0` 容器与 `mysql:8.4` 客户端实测 8 类 TiDB 分布式查询（含游标深分页、`NULLS LAST`、递归时间轴补零、窗口替代 `LATERAL`、多值 JSON 索引与悲观事务幂等 Upsert），并采集包含 `estRows`、`actRows`、`task` (`root` / `cop[tikv]`) 与 `execution info` 的 `EXPLAIN ANALYZE` 执行计划。

## 复现步骤

```bash
docker compose up -d
docker exec hello-docker-tidb-client bash /workspace/scripts/seed.sh
docker exec hello-docker-tidb-client bash /workspace/scripts/run.sh
node scripts/summarize.mjs
docker compose down -v
```
