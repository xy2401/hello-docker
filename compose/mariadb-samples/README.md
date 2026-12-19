# MariaDB 11.8 常用查询与 ANALYZE 执行计划示例

本目录使用官方 `mariadb:11.8` 容器执行 8 类高频 MariaDB SQL 查询，并采集 MariaDB 官方标准 `ANALYZE FORMAT=JSON`（无 `EXPLAIN` 前缀）实测执行计划与 `r_total_time_ms` / `r_rows` 指标。

## 复现步骤

```bash
docker compose up -d
docker exec hello-docker-mariadb bash /workspace/scripts/seed.sh
docker exec hello-docker-mariadb bash /workspace/scripts/run.sh
node scripts/summarize.mjs
docker compose down -v
```
