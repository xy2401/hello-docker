// 按 15 分钟汇总请求量并写入卷起桶 telemetry_rollup（相同 measurement+tags+field+_time 重跑天然幂等覆盖）
from(bucket: "telemetry_lab")
  |> range(start: 2026-10-01T00:00:00Z, stop: 2026-10-01T00:45:00Z)
  |> filter(fn: (r) => r._measurement == "api_metrics" and r.host == "edge-gw-01" and r._field == "req_count")
  |> aggregateWindow(every: 15m, fn: sum, timeSrc: "_start", createEmpty: false)
  |> set(key: "_measurement", value: "api_metrics_15m")
  |> to(bucket: "telemetry_rollup", org: "hello")
  |> keep(columns: ["_time", "_measurement", "region", "host", "_field", "_value"])
