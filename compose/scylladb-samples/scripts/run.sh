#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
ROOT_DIR="$(pwd)"
OUT_DIR="$ROOT_DIR/output"
VER_DIR="$OUT_DIR/.verification"
mkdir -p "$VER_DIR"

CQLSH=(cqlsh "$(hostname -i)" 9042)
RUN_ID="$(date -u +%Y%m%dT%H%M%SZ)-$$"
SCYLLA_VER="$("${CQLSH[@]}" -e "SELECT version FROM system.versions;" 2>/dev/null | awk 'NR==4{gsub(/[[:space:]]/,"",$0); print; exit}' || true)"
if [[ -z "$SCYLLA_VER" ]]; then
  SCYLLA_VER="$("${CQLSH[@]}" -e "SELECT release_version FROM system.local;" | awk 'NR==4{gsub(/[[:space:]]/,"",$0); print; exit}')"
fi

count_table() {
  local tbl="$1"
  "${CQLSH[@]}" -e "SELECT count(*) FROM shop_lab.${tbl};" | awk 'NR==4{gsub(/[[:space:]]/,"",$0); print; exit}'
}

snapshot_counts() {
  printf '{"orders_by_tenant":%s,"telemetry_by_device_day":%s,"metrics_by_region_bucket":%s,"customer_order_timeline":%s,"top_products_by_category":%s,"payment_idempotency":%s}' \
    "$(count_table orders_by_tenant)" \
    "$(count_table telemetry_by_device_day)" \
    "$(count_table metrics_by_region_bucket)" \
    "$(count_table customer_order_timeline)" \
    "$(count_table top_products_by_category)" \
    "$(count_table payment_idempotency)"
}

BEFORE_COUNTS="$(snapshot_counts)"
rm -f "$OUT_DIR"/*.cql.json "$OUT_DIR"/summary.json "$VER_DIR"/*

CASES=(
  "01-shard-aware-clustering-cursor"
  "02-time-bucketed-bypass-cache"
  "03-single-partition-group-by"
  "04-static-column-parent-child"
  "05-per-partition-limit-topn"
  "06-local-secondary-index-lookup"
  "07-writetime-and-collection-meta"
  "08-lwt-if-not-exists-idempotent"
)

for id in "${CASES[@]}"; do
  cql_file="input/${id}.cql"
  raw_cql="$(sed '/^[[:space:]]*--/d' "$cql_file")"
  echo "执行 ${id}.cql……"

  "${CQLSH[@]}" <<CQL >"$VER_DIR/${id}.cqlsh.txt"
CONSISTENCY ONE;
EXPAND ON;
TRACING ON;
${raw_cql}
CQL
done

AFTER_COUNTS="$(snapshot_counts)"
if [[ "$BEFORE_COUNTS" != "$AFTER_COUNTS" ]]; then
  echo "ScyllaDB 种子数据行数在执行前后发生变化，校验失败！before=${BEFORE_COUNTS} after=${AFTER_COUNTS}" >&2
  exit 1
fi

cat >"$VER_DIR/run-meta.json" <<EOF
{
  "runId": "${RUN_ID}",
  "version": "${SCYLLA_VER}",
  "before": ${BEFORE_COUNTS},
  "after": ${AFTER_COUNTS}
}
EOF

echo "{\"status\":\"captured\",\"version\":\"${SCYLLA_VER}\"}"
