# ScyllaDB 2025.2 Shard-per-Core 宽列查询、BYPASS CACHE、本地二级索引与 TRACING 示例

本目录使用官方 `scylladb/scylla:2025.2` 单核轻量开发模式容器（`--smp 1 --memory 750M --developer-mode 1`）实测 8 类 CQL 宽列查询模式（单分片复合聚簇键元组游标翻页、`BYPASS CACHE` 冷区间扫描防冲刷行缓存、单分区 `GROUP BY`、`STATIC` 静态列父子同读、`PER PARTITION LIMIT 2` 分组 Top-2、ScyllaDB 本地二级索引 `((tenant_id), status)` 单核过滤、`WRITETIME` 单元格微秒时间戳以及 LWT `INSERT ... IF NOT EXISTS`），并通过 `TRACING ON` 采集带 `[shard 0]` 核级标识的执行轨迹。

## 复现步骤

```bash
docker compose up -d
docker exec -u root hello-docker-scylladb bash /workspace/scripts/seed.sh
docker exec -u root hello-docker-scylladb bash /workspace/scripts/run.sh
docker exec -u root hello-docker-scylladb chown -R "$(id -u):$(id -g)" /workspace/output
node scripts/summarize.mjs
docker compose down -v
```
