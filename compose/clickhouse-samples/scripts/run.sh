#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
ROOT_DIR="$(pwd)"
OUT_DIR="$ROOT_DIR/output"
VER_DIR="$OUT_DIR/.verification"
mkdir -p "$VER_DIR"

CH_DB="${CLICKHOUSE_DB:-analytics_lab}"
RUN_ID="$(date -u +%Y%m%dT%H%M%SZ)-$$"
RUNNER_SHA="$(sha256sum scripts/run.sh | awk '{print $1}')"
SEED_SHA="$(sha256sum scripts/seed.sh | awk '{print $1}')"
META_SHA="$(sha256sum meta.json | awk '{print $1}')"
CH_VERSION="$(clickhouse-client --query "SELECT version()")"

snapshot_counts() {
  clickhouse-client --database "$CH_DB" --output_format_json_quote_64bit_integers=0 --query "
    SELECT toJSONString(map(
      'span_logs', (SELECT count() FROM span_logs),
      'trades', (SELECT count() FROM trades),
      'fx_rates', (SELECT count() FROM fx_rates),
      'product_metrics', (SELECT count() FROM product_metrics),
      'store_inspections', (SELECT count() FROM store_inspections),
      'doc_changelog', (SELECT count() FROM doc_changelog)
    ))
  "
}

BEFORE_COUNTS="$(snapshot_counts)"
rm -f "$OUT_DIR"/*.sql.json "$OUT_DIR"/summary.json "$VER_DIR"/*

CASES=(
  "01-sparse-pk-keyset-pagination"
  "02-combinators-hll-with-fill"
  "03-numeric-bucket-histogram"
  "04-asof-join-fx-rates"
  "05-limit-by-topn"
  "06-qualify-window-share"
  "07-array-exists-same-element"
  "08-replacing-mergetree-argmax"
)

for id in "${CASES[@]}"; do
  sql_file="input/${id}.sql"
  base_name="${id}.sql"
  raw_json_file="$VER_DIR/${base_name}.envelope.json"
  plan_file="$VER_DIR/${base_name}.plan.txt"

  echo "执行 ${base_name}……"
  raw_sql="$(sed '/^[[:space:]]*--/d' "$sql_file" | sed 's/;[[:space:]]*$//')"

  clickhouse-client --database "$CH_DB" \
    --output_format_json_quote_64bit_integers=0 \
    --format JSON \
    --query "$raw_sql" >"$raw_json_file"

  clickhouse-client --database "$CH_DB" \
    --query "EXPLAIN PLAN indexes = 1 ${raw_sql}" >"$plan_file"
done

AFTER_COUNTS="$(snapshot_counts)"
if [[ "$BEFORE_COUNTS" != "$AFTER_COUNTS" ]]; then
  echo "ClickHouse 种子数据在执行前后发生变化，校验失败！" >&2
  exit 1
fi

echo "{\"status\":\"raw-captured\",\"engine\":\"ClickHouse ${CH_VERSION}\",\"runId\":\"${RUN_ID}\",\"metaSha256\":\"${META_SHA}\",\"runnerSha256\":\"${RUNNER_SHA}\",\"seedSha256\":\"${SEED_SHA}\"}" >"$VER_DIR/run-meta.json"
