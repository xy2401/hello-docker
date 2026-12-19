// schema.fieldsAsCols() 单趟宽表透视同时对齐 req_count 与 err_count 计算错误率
import "influxdata/influxdb/schema"

from(bucket: "telemetry_lab")
  |> range(start: 2026-10-01T00:00:00Z, stop: 2026-10-01T00:45:00Z)
  |> filter(fn: (r) => r._measurement == "api_metrics" and (r._field == "req_count" or r._field == "err_count"))
  |> schema.fieldsAsCols()
  |> map(fn: (r) => ({
    _time: r._time,
    region: r.region,
    host: r.host,
    req_count: r.req_count,
    err_count: r.err_count,
    error_rate_pct: float(v: r.err_count) * 100.0 / float(v: r.req_count),
  }))
  |> group()
  |> sort(columns: ["error_rate_pct", "_time"], desc: true)
  |> limit(n: 6)
