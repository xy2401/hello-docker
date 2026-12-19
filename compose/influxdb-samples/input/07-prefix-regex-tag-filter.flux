// 左锚定前缀正则 =~ /^edge-gw-/ 与 /^\/api\/v2\// 下推 TSM Tag 索引裁剪 Series
from(bucket: "telemetry_lab")
  |> range(start: 2026-10-01T00:00:00Z, stop: 2026-10-01T00:30:00Z)
  |> filter(fn: (r) =>
    r._measurement == "api_metrics" and
    r.host =~ /^edge-gw-/ and
    r.route =~ /^\/api\/v2\// and
    r._field == "latency_ms"
  )
  |> group()
  |> sort(columns: ["_time", "host"])
  |> keep(columns: ["_time", "host", "route", "region", "_value"])
