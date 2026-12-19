# InfluxDB 2.7 Flux 时序聚合、宽表透视与 Profiler 剖析示例

本目录使用官方 `influxdb:2.7` 容器实测 8 类 Flux 时序查询（有界 `range()` 与 Tag 索引下推 + `group()` 全局分页、`aggregateWindow` 15 分钟分桶与 `createEmpty + fill(value: 0)` 空桶补零、`fill(usePrevious: true)` LOCF 前向填充、`schema.fieldsAsCols()` 单趟宽表透视、`group(columns)` + `top(n: 2)`、`timedMovingAverage` 滑动均值、左锚定正则 Tag 剪枝以及 `to(bucket:)` 相同时间戳自然键幂等覆盖写入），并通过 `import "profiler"` 采集 `profiler/query` 与 `profiler/operator` 纳秒级耗时。

## 复现步骤

```bash
docker compose up -d
docker exec -u root hello-docker-influxdb bash /workspace/scripts/seed.sh
docker exec -u root hello-docker-influxdb bash /workspace/scripts/run.sh
docker exec -u root hello-docker-influxdb chown -R "$(id -u):$(id -g)" /workspace/output
node scripts/summarize.mjs
docker compose down -v
```
