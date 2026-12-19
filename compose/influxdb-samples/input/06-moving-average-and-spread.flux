// 15 分钟均值聚合后叠加 timedMovingAverage(every: 15m, period: 30m) 滑动窗口平滑
from(bucket: "telemetry_lab")
  |> range(start: 2026-10-01T00:00:00Z, stop: 2026-10-01T01:30:00Z)
  |> filter(fn: (r) => r._measurement == "api_metrics" and r.host == "edge-gw-01" and r._field == "latency_ms")
  |> aggregateWindow(every: 15m, fn: mean, timeSrc: "_start", createEmpty: false)
  |> timedMovingAverage(every: 15m, period: 30m)
  |> keep(columns: ["_time", "host", "_value"])
