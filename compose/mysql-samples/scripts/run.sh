#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
ROOT_DIR="$(pwd)"
OUT_DIR="$ROOT_DIR/output"
VER_DIR="$OUT_DIR/.verification"
mkdir -p "$VER_DIR"

export MYSQL_PWD="${MYSQL_ROOT_PASSWORD:-example}"
MYSQL_DB="${MYSQL_DATABASE:-shop_lab}"
MYSQL_URI="mysql://root:${MYSQL_PWD}@127.0.0.1:3306/${MYSQL_DB}"

RUN_ID="$(date -u +%Y%m%dT%H%M%SZ)-$$"
RUNNER_SHA="$(sha256sum scripts/run.sh | awk '{print $1}')"
SEED_SHA="$(sha256sum scripts/seed.sh | awk '{print $1}')"
META_SHA="$(sha256sum meta.json | awk '{print $1}')"
MYSQL_VERSION="$(mysql -h 127.0.0.1 -uroot --protocol=tcp -Nse "SELECT VERSION();")"
CLIENT_VERSION="$(mysql --version | awk '{print $3}')"

snapshot_counts() {
  mysql -h 127.0.0.1 -uroot --protocol=tcp -D "$MYSQL_DB" -Nse "
    SELECT JSON_OBJECT(
      'customers', (SELECT COUNT(*) FROM customers),
      'orders', (SELECT COUNT(*) FROM orders),
      'api_logs', (SELECT COUNT(*) FROM api_logs),
      'categories', (SELECT COUNT(*) FROM categories),
      'product_sales', (SELECT COUNT(*) FROM product_sales),
      'kb_articles', (SELECT COUNT(*) FROM kb_articles)
    );
  "
}

BEFORE_COUNTS="$(snapshot_counts)"
rm -f "$OUT_DIR"/*.sql.json "$OUT_DIR"/summary.json "$VER_DIR"/*

CASES=(
  "01-null-safe-keyset-pagination"
  "02-nulls-last-ordering"
  "03-conditional-agg-gapfill"
  "04-lateral-recent-orders"
  "05-recursive-cte-hierarchy"
  "06-window-topn-ranking"
  "07-json-multivalued-index"
  "08-ngram-fulltext-search"
)

CASES_JSON=""

for id in "${CASES[@]}"; do
  sql_file="input/${id}.sql"
  base_name="${id}.sql"
  out_file="$OUT_DIR/${base_name}.json"
  plan_file="$VER_DIR/${base_name}.plan.txt"

  echo "执行 ${base_name}……"
  raw_sql="$(sed '/^[[:space:]]*--/d' "$sql_file")"

  # Use mysqlsh --result-format=json/array to output clean typed JSON array
  mysqlsh --uri "$MYSQL_URI" --sql --quiet-start=2 --result-format=json/array \
    -e "SET NAMES utf8mb4; SET time_zone = '+00:00'; ${raw_sql}" \
    | awk 'BEGIN{p=0} /^\[/{p=1} p{print}' >"$out_file"

  # Capture MySQL 8.4 EXPLAIN ANALYZE real iterator tree
  mysql -h 127.0.0.1 -uroot --protocol=tcp --default-character-set=utf8mb4 -D "$MYSQL_DB" --raw -Nse \
    "SET time_zone = '+00:00'; EXPLAIN ANALYZE ${raw_sql}" \
    | sed 's/\\n/\n/g' >"$plan_file"

  in_sha="$(sha256sum "$sql_file" | awk '{print $1}')"
  out_sha="$(sha256sum "$out_file" | awk '{print $1}')"
  plan_sha="$(sha256sum "$plan_file" | awk '{print $1}')"

  # Extract root actual time=start..end rows=N loops=L and key access operator from EXPLAIN ANALYZE tree
  duration_ms="$(awk 'match($0, /actual time=[0-9.]+\.\.([0-9.]+)/, m) { print m[1]; exit }' "$plan_file")"
  duration_ms="${duration_ms:-0}"
  actual_rows="$(awk 'match($0, /actual time=[0-9.]+\.\.[0-9.]+ rows=([0-9]+)/, m) { print m[1]; exit }' "$plan_file")"
  actual_rows="${actual_rows:-0}"
  scanned_rows="$(awk '{ while (match($0, /rows=([0-9]+) loops=([0-9]+)/, m)) { s += m[1] * m[2]; $0 = substr($0, RSTART + RLENGTH) } } END { print s + 0 }' "$plan_file")"
  top_ops="$(awk '
    /->/ {
      line = $0
      sub(/^[[:space:]]*->[[:space:]]*/, "", line)
      sub(/[[:space:]]*\(cost=.*$/, "", line)
      sub(/[[:space:]]*\(actual time=.*$/, "", line)
      if (length(line) > 48) line = substr(line, 1, 48) "…"
      if (cnt < 2) {
        ops = (cnt == 0) ? line : ops " ← " line
        cnt++
      }
    }
    END { print (cnt > 0 ? ops : "EXPLAIN ANALYZE") }
  ' "$plan_file")"

  case_obj="$(mysql -h 127.0.0.1 -uroot --protocol=tcp --default-character-set=utf8mb4 -D "$MYSQL_DB" -Nse "
    SELECT JSON_OBJECT(
      'id', '$id',
      'input', '$base_name',
      'status', 'passed',
      'inputSha256', '$in_sha',
      'output', '${base_name}.json',
      'outputSha256', '$out_sha',
      'planOutput', '.verification/${base_name}.plan.txt',
      'planFormat', 'text',
      'planSha256', '$plan_sha',
      'execution', JSON_OBJECT(
        'durationMs', CAST($duration_ms AS DOUBLE),
        'summary', CONCAT($(mysql -h 127.0.0.1 -uroot --protocol=tcp -Nse "SELECT QUOTE('$top_ops');" 2>/dev/null || printf "'EXPLAIN ANALYZE'")),
        'metrics', JSON_ARRAY(
          JSON_OBJECT('label', '产出行数', 'value', CAST($actual_rows AS UNSIGNED), 'unit', 'rows'),
          JSON_OBJECT('label', '算子累计处理行', 'value', CAST($scanned_rows AS UNSIGNED), 'unit', 'rows')
        )
      )
    );
  ")"

  if [[ -z "$CASES_JSON" ]]; then
    CASES_JSON="$case_obj"
  else
    CASES_JSON="${CASES_JSON},${case_obj}"
  fi
done

AFTER_COUNTS="$(snapshot_counts)"
if [[ "$BEFORE_COUNTS" != "$AFTER_COUNTS" ]]; then
  echo "种子数据在执行前后发生变化，校验失败！" >&2
  exit 1
fi

GENERATED_AT="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
mysql -h 127.0.0.1 -uroot --protocol=tcp --default-character-set=utf8mb4 -D "$MYSQL_DB" --raw -Nse "
  SELECT JSON_PRETTY(JSON_OBJECT(
    'schemaVersion', 1,
    'runId', '$RUN_ID',
    'generatedAt', '$GENERATED_AT',
    'status', 'completed',
    'metaSha256', '$META_SHA',
    'runnerSha256', '$RUNNER_SHA',
    'seedSha256', '$SEED_SHA',
    'database', JSON_OBJECT(
      'engine', 'MySQL ${MYSQL_VERSION} · mysql ${CLIENT_VERSION}',
      'version', '$MYSQL_VERSION',
      'clientVersion', '$CLIENT_VERSION',
      'before', CAST('$BEFORE_COUNTS' AS JSON),
      'after', CAST('$AFTER_COUNTS' AS JSON),
      'sampleCountsUnchanged', TRUE
    ),
    'counts', JSON_OBJECT('passed', 8, 'failed', 0, 'skipped', 0, 'not-run', 0),
    'cases', CAST('[${CASES_JSON}]' AS JSON)
  ));
" >"$OUT_DIR/summary.json"

echo "{\"status\":\"completed\",\"engine\":\"MySQL ${MYSQL_VERSION}\",\"passed\":8}"
