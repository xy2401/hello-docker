// 连续水位指标 15 分钟均值降采样 + fill(usePrevious: true) LOCF 前向填充
from(bucket: "telemetry_lab")
  |> range(start: 2026-10-01T00:00:00Z, stop: 2026-10-01T01:30:00Z)
  |> filter(fn: (r) => r._measurement == "node_telemetry" and r.host == "edge-gw-01" and r._field == "cpu_pct")
  |> aggregateWindow(every: 15m, fn: mean, timeSrc: "_start", createEmpty: true)
  |> fill(usePrevious: true)
  |> keep(columns: ["_time", "host", "_value"])
