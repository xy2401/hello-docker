# Oracle AI Database 26ai 常用查询与 DBMS_XPLAN 执行计划示例

本目录使用可免登录直接拉取的官方 `container-registry.oracle.com/database/free:23.26.4.0-lite` 容器，实测 8 类 Oracle 26ai 核心查询（含空串等价 `NULL`、`DECODE`、26ai `FILTER`、26ai `QUALIFY`、`CONNECT BY NOCYCLE`、`IGNORE NULLS`、二进制 OSON `JSON_TABLE` 及 `MERGE` + `JSON_TRANSFORM`），并通过 `DBMS_XPLAN.DISPLAY_CURSOR(NULL, NULL, 'ALLSTATS LAST')` 采集真实 `E-Rows` vs `A-Rows` 与 `Buffers` 一致性读执行计划。

## 复现步骤

```bash
docker compose up -d
docker exec hello-docker-oracle bash /workspace/scripts/seed.sh
docker exec -u root hello-docker-oracle bash /workspace/scripts/run.sh
node scripts/summarize.mjs
docker compose down -v
```
