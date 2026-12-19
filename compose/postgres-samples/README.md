# PostgreSQL 18 Compose、确定性样例与执行计划采集

从 `hello-docker` 仓库根目录进入 `compose/postgres-samples/`，使用固定 SHA-256 摘要的 `postgres:18-alpine` 容器一次完成种子数据初始化、查询结果生成与 `EXPLAIN (ANALYZE, BUFFERS)` 实测采集：

```bash
cd compose/postgres-samples

docker compose up -d
docker exec hello-docker-postgres sh /workspace/scripts/seed.sh
docker exec hello-docker-postgres sh /workspace/scripts/run.sh
docker compose down
```

## 案例覆盖范围

`input/` 中的每个 `.sql` 文件仅包含单条可直接阅读与运行的 PostgreSQL 语句：

| 输入文件 | 覆盖主题 |
| --- | --- |
| [01-keyset-pagination.sql](input/01-keyset-pagination.sql) | `(created_at, id) < (...)` 行值游标深分页与 `IS NOT DISTINCT FROM` 空值安全过滤 |
| [02-filter-date-bin-gapfill.sql](input/02-filter-date-bin-gapfill.sql) | `COUNT(*) FILTER (WHERE ...)`、`date_bin` 15 分钟分桶与 `generate_series` 空桶补零 |
| [03-width-bucket-distribution.sql](input/03-width-bucket-distribution.sql) | `width_bucket` 自定义边界数组统计金额区间分布 |
| [04-lateral-top-orders.sql](input/04-lateral-top-orders.sql) | `LEFT JOIN LATERAL` 为每位 VIP 客户取最高额前 2 笔订单 |
| [05-recursive-cte-cycle.sql](input/05-recursive-cte-cycle.sql) | 递归 CTE 原生 `CYCLE` 防环层级展开 |
| [06-distinct-on-latest.sql](input/06-distinct-on-latest.sql) | `DISTINCT ON (service)` 取各服务最新健康心跳 |
| [07-jsonb-path-gin.sql](input/07-jsonb-path-gin.sql) | `JSONB` `@?` 同元素多条件路径过滤命中 `jsonb_path_ops` GIN 索引 |
| [08-upsert-returning-old-new.sql](input/08-upsert-returning-old-new.sql) | PostgreSQL 18 `ON CONFLICT DO UPDATE` 配合 `RETURNING OLD.*, NEW.*`（在 `BEGIN ... ROLLBACK` 事务中隔离采集） |

直接结果写入 `output/*.sql.json`；实测执行计划原文保存在 `output/.verification/*.sql.plan.txt`，SHA-256 哈希、前后行数一致性校验与 `Shared Hit / Read` 指标汇总于 `output/summary.json`。
