// 按 region 重分组后使用 top(n: 2) 获取每个地域延迟最高的前 2 条采样记录
from(bucket: "telemetry_lab")
  |> range(start: 2026-10-01T00:00:00Z, stop: 2026-10-01T01:30:00Z)
  |> filter(fn: (r) => r._measurement == "api_metrics" and r._field == "latency_ms")
  |> group(columns: ["region"])
  |> top(n: 2, columns: ["_value", "_time"])
  |> keep(columns: ["region", "host", "route", "_time", "_value"])
