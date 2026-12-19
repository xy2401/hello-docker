#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
INFLUX_URL="http://127.0.0.1:8086"
ORG="hello"
TOKEN="hello-sql-token"

echo "等待 InfluxDB 2.7 就绪（最多 90 秒）……"
for ((i = 0; i < 90; i++)); do
  if influx ping --host "$INFLUX_URL" >/dev/null 2>&1; then
    if influx bucket list --host "$INFLUX_URL" --org "$ORG" --token "$TOKEN" >/dev/null 2>&1; then
      break
    fi
  fi
  if (( i == 89 )); then
    echo "InfluxDB 2.7 未能在 90 秒内就绪" >&2
    exit 1
  fi
  sleep 1
done

echo "初始化 InfluxDB 2.7 telemetry_lab 与 telemetry_rollup 桶及确定性 Line Protocol 种子点……"
# 重建主实验桶与卷起目标桶以保证幂等重跑
for b in telemetry_lab telemetry_rollup; do
  bid="$(influx bucket list --host "$INFLUX_URL" --org "$ORG" --token "$TOKEN" --name "$b" --hide-headers 2>/dev/null | awk 'NR==1{print $1}' || true)"
  if [[ -n "$bid" ]]; then
    influx bucket delete --host "$INFLUX_URL" --token "$TOKEN" --id "$bid" >/dev/null
  fi
  influx bucket create --host "$INFLUX_URL" --org "$ORG" --token "$TOKEN" --name "$b" >/dev/null
done

# 写入确定性 Line Protocol 时序点（故意留出 2026-10-01T00:45:00Z ~ 01:00:00Z 采集断流空白桶以验证 createEmpty/LOCF）
influx write \
  --host "$INFLUX_URL" \
  --org "$ORG" \
  --token "$TOKEN" \
  --bucket telemetry_lab \
  --precision s <<'LP'
api_metrics,region=cn-east,host=edge-gw-01,route=/api/v2/orders req_count=120i,err_count=3i,latency_ms=42.5 1790813100
api_metrics,region=cn-east,host=edge-gw-02,route=/api/v2/orders req_count=95i,err_count=1i,latency_ms=38.0 1790813220
api_metrics,region=cn-south,host=core-pay-01,route=/api/v2/checkout req_count=80i,err_count=6i,latency_ms=118.4 1790813340
api_metrics,region=cn-east,host=edge-gw-01,route=/api/v2/payments req_count=140i,err_count=7i,latency_ms=65.2 1790813520
api_metrics,region=cn-north,host=data-sync-01,route=/api/v1/export req_count=50i,err_count=2i,latency_ms=210.0 1790813640
api_metrics,region=cn-east,host=edge-gw-01,route=/api/v2/orders req_count=160i,err_count=4i,latency_ms=54.0 1790813820
api_metrics,region=cn-east,host=edge-gw-02,route=/api/v2/payments req_count=110i,err_count=9i,latency_ms=92.8 1790814120
api_metrics,region=cn-south,host=core-pay-01,route=/api/v2/checkout req_count=105i,err_count=2i,latency_ms=74.6 1790814420
api_metrics,region=cn-east,host=edge-gw-01,route=/api/v2/orders req_count=185i,err_count=5i,latency_ms=49.0 1790814720
api_metrics,region=cn-north,host=data-sync-01,route=/api/v1/export req_count=64i,err_count=1i,latency_ms=175.5 1790815020
api_metrics,region=cn-east,host=edge-gw-01,route=/api/v2/orders req_count=150i,err_count=2i,latency_ms=44.2 1790816520
api_metrics,region=cn-south,host=core-pay-01,route=/api/v2/checkout req_count=98i,err_count=3i,latency_ms=81.0 1790816820
api_metrics,region=cn-east,host=edge-gw-01,route=/api/v2/payments req_count=130i,err_count=1i,latency_ms=51.6 1790817420
node_telemetry,region=cn-east,host=edge-gw-01 cpu_pct=41.2 1790813100
node_telemetry,region=cn-east,host=edge-gw-01 cpu_pct=46.8 1790813820
node_telemetry,region=cn-east,host=edge-gw-01 cpu_pct=52.5 1790814720
node_telemetry,region=cn-east,host=edge-gw-01 cpu_pct=48.0 1790816520
node_telemetry,region=cn-east,host=edge-gw-01 cpu_pct=44.6 1790817420
LP

echo "InfluxDB 2.7 时序种子点写入完成。"
