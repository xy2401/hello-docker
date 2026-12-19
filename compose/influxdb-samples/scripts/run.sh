#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
ROOT_DIR="$(pwd)"
OUT_DIR="$ROOT_DIR/output"
VER_DIR="$OUT_DIR/.verification"
mkdir -p "$VER_DIR"

INFLUX_URL="http://127.0.0.1:8086"
ORG="hello"
TOKEN="hello-sql-token"
RUN_ID="$(date -u +%Y%m%dT%H%M%SZ)-$$"
INF_VER="$(influxd version 2>/dev/null | awk '{print $2}' || echo '2.7')"

reset_rollup_bucket() {
  local bid
  bid="$(influx bucket list --host "$INFLUX_URL" --org "$ORG" --token "$TOKEN" --name telemetry_rollup --hide-headers 2>/dev/null | awk 'NR==1{print $1}' || true)"
  if [[ -n "$bid" ]]; then
    influx bucket delete --host "$INFLUX_URL" --token "$TOKEN" --id "$bid" >/dev/null
  fi
  influx bucket create --host "$INFLUX_URL" --org "$ORG" --token "$TOKEN" --name telemetry_rollup >/dev/null
}

count_bucket_points() {
  local bucket="$1"
  local csv
  csv="$(influx query --host "$INFLUX_URL" --org "$ORG" --token "$TOKEN" --raw "
    from(bucket: \"${bucket}\")
      |> range(start: 2026-09-30T00:00:00Z, stop: 2026-10-02T00:00:00Z)
      |> group()
      |> count()
      |> keep(columns: [\"_value\"])
  " | tr -d '\r')"
  local val
  val="$(printf '%s\n' "$csv" | awk -F',' '!/^#/ && NF>=4 && $4 ~ /^[0-9]+$/ {print $4; exit}')"
  echo "${val:-0}"
}

snapshot_counts() {
  local main_pts rollup_pts
  main_pts="$(count_bucket_points telemetry_lab)"
  rollup_pts="$(count_bucket_points telemetry_rollup)"
  printf '{"telemetry_lab_points":%s,"telemetry_rollup_points":%s}' "$main_pts" "$rollup_pts"
}

reset_rollup_bucket
BEFORE_COUNTS="$(snapshot_counts)"
rm -f "$OUT_DIR"/*.flux.json "$OUT_DIR"/summary.json "$VER_DIR"/*

CASES=(
  "01-tag-prune-sort-limit"
  "02-aggregate-window-gapfill-zero"
  "03-aggregate-window-locf"
  "04-fields-as-cols-error-rate"
  "05-group-by-region-topn"
  "06-moving-average-and-spread"
  "07-prefix-regex-tag-filter"
  "08-idempotent-point-to-bucket"
)

for id in "${CASES[@]}"; do
  flux_file="input/${id}.flux"
  echo "执行 ${id}.flux……"

  # 1) 执行原始 Flux 获取业务结果表
  influx query --host "$INFLUX_URL" --org "$ORG" --token "$TOKEN" --raw - <"$flux_file" >"$VER_DIR/${id}.result.csv"
  if [[ "$id" == "08-idempotent-point-to-bucket" ]]; then
    rollup_first="$(count_bucket_points telemetry_rollup)"
  fi

  # 若为 08 幂等写入，连续执行第 2 次并启用 profiler 验证重复写入点数不变且采集真实算子耗时
  awk '
    BEGIN { print "import \"profiler\"" }
    /^[[:space:]]*\/\// { next }
    /^[[:space:]]*import[[:space:]]/ { print; next }
    { body[++n] = $0 }
    END {
      print "option profiler.enabledProfilers = [\"query\", \"operator\"]"
      for (i = 1; i <= n; i++) print body[i]
    }
  ' "$flux_file" | influx query --host "$INFLUX_URL" --org "$ORG" --token "$TOKEN" --raw - >"$VER_DIR/${id}.profile.csv"

  if [[ "$id" == "08-idempotent-point-to-bucket" ]]; then
    rollup_after_double_write="$(count_bucket_points telemetry_rollup)"
    if [[ "$rollup_first" == "0" || "$rollup_after_double_write" != "$rollup_first" ]]; then
      echo "幂等校验失败：首次写入 ${rollup_first} 点，二次重复写入后变为 ${rollup_after_double_write} 点" >&2
      exit 1
    fi
    reset_rollup_bucket
  fi
done

AFTER_COUNTS="$(snapshot_counts)"
if [[ "$BEFORE_COUNTS" != "$AFTER_COUNTS" ]]; then
  echo "时序种子点数在执行前后发生变化，校验失败！before=${BEFORE_COUNTS} after=${AFTER_COUNTS}" >&2
  exit 1
fi

cat >"$VER_DIR/run-meta.json" <<EOF
{
  "runId": "${RUN_ID}",
  "version": "${INF_VER}",
  "before": ${BEFORE_COUNTS},
  "after": ${AFTER_COUNTS}
}
EOF

echo "{\"status\":\"captured\",\"version\":\"${INF_VER}\"}"
