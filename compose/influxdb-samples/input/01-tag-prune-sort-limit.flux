// 有界 range() + Tag 索引下推 + 空参数 group() 合表实现跨主机全局排序分页
from(bucket: "telemetry_lab")
  |> range(start: 2026-10-01T00:00:00Z, stop: 2026-10-01T01:30:00Z)
  |> filter(fn: (r) => r._measurement == "api_metrics" and r.region == "cn-east" and r._field == "latency_ms")
  |> group()
  |> sort(columns: ["_time", "host"], desc: true)
  |> limit(n: 5)
  |> keep(columns: ["_time", "region", "host", "route", "_value"])
