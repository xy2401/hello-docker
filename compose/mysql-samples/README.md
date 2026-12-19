# MySQL 8.4 Compose、确定性样例与 EXPLAIN ANALYZE 采集

从 `hello-docker` 仓库根目录进入 `compose/mysql-samples/`，使用固定 SHA-256 摘要的 `mysql:8.4` 容器一次完成种子数据初始化、查询结果采集与 `EXPLAIN ANALYZE` 树状执行计划实测：

```bash
cd compose/mysql-samples

docker compose up -d
docker exec hello-docker-mysql bash /workspace/scripts/seed.sh
docker exec hello-docker-mysql bash /workspace/scripts/run.sh
docker compose down
```

## 案例覆盖范围

| 输入文件 | 覆盖主题 |
| --- | --- |
| [01-null-safe-keyset-pagination.sql](input/01-null-safe-keyset-pagination.sql) | `<=>` 空值安全相等与复合索引最左前缀行值游标深分页 |
| [02-nulls-last-ordering.sql](input/02-nulls-last-ordering.sql) | `ORDER BY (shipped_at IS NULL) ASC` 模拟 `NULLS LAST` |
| [03-conditional-agg-gapfill.sql](input/03-conditional-agg-gapfill.sql) | 递归 CTE 时间轴、`SUM(CASE WHEN ...)` 与 15 分钟分桶补零 |
| [04-lateral-recent-orders.sql](input/04-lateral-recent-orders.sql) | MySQL 8.0.14+ `LEFT JOIN LATERAL` 横向关联每位客户高额订单 |
| [05-recursive-cte-hierarchy.sql](input/05-recursive-cte-hierarchy.sql) | 递归 CTE 锚点 `CAST` 扩宽路径容量与 `LOCATE` 防环 |
| [06-window-topn-ranking.sql](input/06-window-topn-ranking.sql) | `ROW_NUMBER() OVER (...)` 派生表分组 Top-N |
| [07-json-multivalued-index.sql](input/07-json-multivalued-index.sql) | `MEMBER OF` 命中 InnoDB 多值索引与 `JSON_TABLE` 展开 |
| [08-ngram-fulltext-search.sql](input/08-ngram-fulltext-search.sql) | `WITH PARSER ngram` 中文全文索引相关性检索 |

直接查询结果写入 `output/*.sql.json`，`EXPLAIN ANALYZE` 树状实测计划保存在 `output/.verification/*.sql.plan.txt`，SHA-256 校验与汇总指标写入 `output/summary.json`。
