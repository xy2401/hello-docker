# ClickHouse 25.8 Compose、确定性样例与颗粒剪枝计划采集

从 `hello-docker` 仓库根目录进入 `compose/clickhouse-samples/`，启动固定 SHA-256 摘要的 `clickhouse-server:25.8` 容器完成列式种子数据初始化、查询结果采集与 `EXPLAIN PLAN indexes = 1` 稀疏主键剪枝计划实测：

```bash
cd compose/clickhouse-samples

docker compose up -d
docker exec hello-docker-clickhouse bash /workspace/scripts/seed.sh
docker exec hello-docker-clickhouse bash /workspace/scripts/run.sh
node scripts/summarize.mjs
docker compose down
```

## 案例覆盖范围

| 输入文件 | 覆盖主题 |
| --- | --- |
| [01-sparse-pk-keyset-pagination.sql](input/01-sparse-pk-keyset-pagination.sql) | `MergeTree` 稀疏主键前缀 Granules 剪枝与元组游标翻页 |
| [02-combinators-hll-with-fill.sql](input/02-combinators-hll-with-fill.sql) | `countIf` 组合子、`uniq` HLL 去重与 `WITH FILL ... INTERPOLATE` 原生补零 |
| [03-numeric-bucket-histogram.sql](input/03-numeric-bucket-histogram.sql) | `intDiv` 数值等宽分桶与 `quantile(0.95)` 分位数统计 |
| [04-asof-join-fx-rates.sql](input/04-asof-join-fx-rates.sql) | 大表在左、小表在右的 `ASOF LEFT JOIN` 时序最近邻汇率对齐 |
| [05-limit-by-topn.sql](input/05-limit-by-topn.sql) | `LIMIT n BY` 专有零子查询分组 Top-N |
| [06-qualify-window-share.sql](input/06-qualify-window-share.sql) | `QUALIFY` 窗口过滤与分组营收占比 |
| [07-array-exists-same-element.sql](input/07-array-exists-same-element.sql) | `arrayExists` 平行数组同元素多条件向量化匹配 |
| [08-replacing-mergetree-argmax.sql](input/08-replacing-mergetree-argmax.sql) | `ReplacingMergeTree` 单趟 `argMax` 强一致最新状态去重 |

直接查询结果写入 `output/*.sql.json`，`EXPLAIN PLAN indexes = 1` 剪枝计划保存在 `output/.verification/*.sql.plan.txt`，SHA-256 哈希与扫描行数/字节/颗粒统计保存在 `output/summary.json`。
