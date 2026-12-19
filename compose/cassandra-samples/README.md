# Apache Cassandra 5.0 宽列分区建模、SAI 索引、LWT 与 TRACING 剖析示例

本目录使用官方 `cassandra:5.0` 单节点容器实测 8 类 CQL 宽列查询模式（单分区复合聚簇键元组游标翻页、按天复合时间桶分区键、单分区 `GROUP BY`、`STATIC` 静态列父子同读、`PER PARTITION LIMIT 2` 分组 Top-2、Cassandra 5.0 原生 `USING 'sai'` 标量与集合 `CONTAINS` 检索、专用 `COUNTER` 计数表以及 Paxos `INSERT ... IF NOT EXISTS` 轻量级事务），并通过 `cqlsh` 的 `TRACING ON` 采集协调节点与存储引擎的微秒级事件轨迹。

## 复现步骤

```bash
docker compose up -d
docker exec -u root hello-docker-cassandra bash /workspace/scripts/seed.sh
docker exec -u root hello-docker-cassandra bash /workspace/scripts/run.sh
docker exec -u root hello-docker-cassandra chown -R "$(id -u):$(id -g)" /workspace/output
node scripts/summarize.mjs
docker compose down -v
```
