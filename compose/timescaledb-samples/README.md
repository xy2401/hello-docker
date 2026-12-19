# TimescaleDB 2.21 时序超表查询与执行计划示例

本目录使用官方 `timescale/timescaledb:2.21.0-pg17` 容器构建按天分块的时序超表（Hypertable），实测采集 Chunk 裁剪、`time_bucket_gapfill` + `locf`/`interpolate`、`Custom Scan (SkipScan)` 等 8 类查询结果与 `EXPLAIN (ANALYZE, BUFFERS)` 执行计划。

## 复现步骤

```bash
docker compose up -d
docker exec hello-docker-timescaledb sh /workspace/scripts/seed.sh
docker exec hello-docker-timescaledb sh /workspace/scripts/run.sh
docker compose down -v
```
