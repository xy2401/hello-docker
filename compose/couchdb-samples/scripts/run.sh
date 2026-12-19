#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
ROOT_DIR="$(pwd)"
OUT_DIR="$ROOT_DIR/output"
VER_DIR="$OUT_DIR/.verification"
mkdir -p "$VER_DIR"

COUCH_URL="http://127.0.0.1:5984"
AUTH=(-u "hello:Hello_sql_2026!")
RUN_ID="$(date -u +%Y%m%dT%H%M%SZ)-$$"
ROOT_INFO="$(curl -fsS "${AUTH[@]}" "${COUCH_URL}/")"

reset_tx_db() {
  curl -fsS "${AUTH[@]}" -X DELETE "${COUCH_URL}/shop_lab_tx" >/dev/null 2>&1 || true
  curl -fsS "${AUTH[@]}" -X PUT "${COUCH_URL}/shop_lab_tx" >/dev/null
  curl -fsS "${AUTH[@]}" -X PUT "${COUCH_URL}/shop_lab_tx/TX-IDEMPOTENT-01" \
    -H 'Content-Type: application/json' \
    -d '{"event_id":"EVT-9001","tenant":"cn-east","status":"APPLIED","amount":260}' >/dev/null
}

snapshot_counts() {
  local main_info tx_info
  main_info="$(curl -fsS "${AUTH[@]}" "${COUCH_URL}/shop_lab")"
  tx_info="$(curl -fsS "${AUTH[@]}" "${COUCH_URL}/shop_lab_tx")"
  printf '{"shop_lab_doc_count":%s,"shop_lab_del_count":%s,"shop_lab_tx_doc_count":%s}' \
    "$(printf '%s' "$main_info" | sed -n 's/.*"doc_count":\([0-9]*\).*/\1/p')" \
    "$(printf '%s' "$main_info" | sed -n 's/.*"doc_del_count":\([0-9]*\).*/\1/p')" \
    "$(printf '%s' "$tx_info" | sed -n 's/.*"doc_count":\([0-9]*\).*/\1/p')"
}

reset_tx_db
BEFORE_COUNTS="$(snapshot_counts)"
rm -f "$OUT_DIR"/*.json "$VER_DIR"/*

MANGO_CASES=(
  "01-mango-composite-range"
  "02-mango-keyset-cursor"
  "03-null-vs-missing-exists"
  "04-array-all-and-in"
  "05-elem-match-object-array"
  "06-partial-filter-index"
)

for id in "${MANGO_CASES[@]}"; do
  in_file="input/${id}.json"
  resp_file="$VER_DIR/${id}.resp.json"
  plan_file="$VER_DIR/${id}.plan.json"

  echo "执行 ${id}.json……"
  curl -fsS "${AUTH[@]}" -X POST "${COUCH_URL}/shop_lab/_find" \
    -H 'Content-Type: application/json' \
    --data-binary @"$in_file" >"$resp_file"

  curl -fsS "${AUTH[@]}" -X POST "${COUCH_URL}/shop_lab/_explain" \
    -H 'Content-Type: application/json' \
    --data-binary @"$in_file" >"$plan_file"
done

# 07: MapReduce View POST + _design/analytics/_info 视图索引剖析
echo "执行 07-mapreduce-grouped-stats.json……"
t0_ns="$(date +%s%N)"
curl -fsS "${AUTH[@]}" -X POST "${COUCH_URL}/shop_lab/_design/analytics/_view/sales_by_category_bucket" \
  -H 'Content-Type: application/json' \
  --data-binary @"input/07-mapreduce-grouped-stats.json" >"$VER_DIR/07-mapreduce-grouped-stats.resp.json"
t1_ns="$(date +%s%N)"
view_ms="$(awk -v a="$t0_ns" -v b="$t1_ns" 'BEGIN { printf "%.3f", (b - a) / 1000000 }')"
ddoc_info="$(curl -fsS "${AUTH[@]}" "${COUCH_URL}/shop_lab/_design/analytics/_info")"
cat >"$VER_DIR/07-mapreduce-grouped-stats.plan.json" <<EOF
{
  "endpoint": "POST /shop_lab/_design/analytics/_view/sales_by_category_bucket",
  "engine": "mapreduce_btree_view",
  "reducer": "_stats (native Erlang)",
  "elapsed_ms": ${view_ms},
  "design_info": ${ddoc_info}
}
EOF

# 08: _bulk_docs MVCC 乐观并发冲突检测（执行后重置隔离库 shop_lab_tx）
echo "执行 08-mvcc-bulk-docs-upsert.json……"
t0_ns="$(date +%s%N)"
curl -fsS "${AUTH[@]}" -X POST "${COUCH_URL}/shop_lab_tx/_bulk_docs" \
  -H 'Content-Type: application/json' \
  --data-binary @"input/08-mvcc-bulk-docs-upsert.json" >"$VER_DIR/08-mvcc-bulk-docs-upsert.resp.json"
t1_ns="$(date +%s%N)"
bulk_ms="$(awk -v a="$t0_ns" -v b="$t1_ns" 'BEGIN { printf "%.3f", (b - a) / 1000000 }')"
tx_after_write="$(curl -fsS "${AUTH[@]}" "${COUCH_URL}/shop_lab_tx/_all_docs?include_docs=true")"
cat >"$VER_DIR/08-mvcc-bulk-docs-upsert.plan.json" <<EOF
{
  "endpoint": "POST /shop_lab_tx/_bulk_docs",
  "concurrency_model": "MVCC _id + _rev optimistic concurrency (non-atomic per-doc conflict isolation)",
  "elapsed_ms": ${bulk_ms},
  "tx_db_snapshot_before_rollback": ${tx_after_write}
}
EOF
reset_tx_db

AFTER_COUNTS="$(snapshot_counts)"
if [[ "$BEFORE_COUNTS" != "$AFTER_COUNTS" ]]; then
  echo "种子文档数量在执行前后发生变化，校验失败！before=${BEFORE_COUNTS} after=${AFTER_COUNTS}" >&2
  exit 1
fi

cat >"$VER_DIR/run-meta.json" <<EOF
{
  "runId": "${RUN_ID}",
  "rootInfo": ${ROOT_INFO},
  "before": ${BEFORE_COUNTS},
  "after": ${AFTER_COUNTS}
}
EOF

echo "{\"status\":\"captured\",\"cases\":8}"
