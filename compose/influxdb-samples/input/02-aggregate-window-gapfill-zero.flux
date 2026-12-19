// 15 分钟窗口汇总 + createEmpty: true + fill(value: 0) 对 00:45 断流窗口补零
from(bucket: "telemetry_lab")
  |> range(start: 2026-10-01T00:00:00Z, stop: 2026-10-01T01:30:00Z)
  |> filter(fn: (r) => r._measurement == "api_metrics" and r.host == "edge-gw-01" and r._field == "req_count")
  |> aggregateWindow(every: 15m, fn: sum, timeSrc: "_start", createEmpty: true)
  |> fill(value: 0)
  |> keep(columns: ["_time", "host", "_value"])
