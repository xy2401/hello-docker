# SQL Server 2022 T-SQL 查询与执行计划剖析示例

本目录使用官方 `mcr.microsoft.com/mssql/server:2022-CU14-ubuntu-22.04` 容器实测 8 类 T-SQL 高频查询（含 `IS NOT DISTINCT FROM`、`DATE_BUCKET`、`OUTER APPLY`、`IGNORE NULLS`、`OPENJSON` 及 `MERGE WITH (HOLDLOCK) ... OUTPUT`），并采集真实执行计划算子树与 `STATISTICS IO`（`logical reads`）指标。

## 复现步骤

```bash
docker compose up -d
docker exec -u root hello-docker-mssqlserver bash /workspace/scripts/seed.sh
docker exec -u root hello-docker-mssqlserver bash /workspace/scripts/run.sh
node scripts/summarize.mjs
docker compose down -v
```
