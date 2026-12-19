#!/usr/bin/env sh
set -eu

cd "$(dirname "$0")/.."
ROOT_DIR="$(pwd)"
OUT_DIR="$ROOT_DIR/output"
VER_DIR="$OUT_DIR/.verification"
mkdir -p "$VER_DIR"

export PGPASSWORD="${POSTGRES_PASSWORD:-example}"
PGUSER="${POSTGRES_USER:-postgres}"
PGDB="${POSTGRES_DB:-shop_lab}"

RUN_ID="$(date -u +%Y%m%dT%H%M%SZ)-$$"
RUNNER_SHA="$(sha256sum scripts/run.sh | awk '{print $1}')"
SEED_SHA="$(sha256sum scripts/seed.sh | awk '{print $1}')"
META_SHA="$(sha256sum meta.json | awk '{print $1}')"
PG_VERSION="$(psql -h 127.0.0.1 -U "$PGUSER" -d "$PGDB" -Atqc "SHOW server_version;")"
PSQL_VERSION="$(psql --version | awk '{print $3}')"

snapshot_counts() {
  psql -h 127.0.0.1 -U "$PGUSER" -d "$PGDB" -Atqc "
    SELECT json_build_object(
      'customers', (SELECT count(*) FROM customers),
      'orders', (SELECT count(*) FROM orders),
      'api_logs', (SELECT count(*) FROM api_logs),
      'categories', (SELECT count(*) FROM categories),
      'service_heartbeats', (SELECT count(*) FROM service_heartbeats),
      'inventory', (SELECT count(*) FROM inventory),
      'inventory_sum', (SELECT sum(stock) FROM inventory)
    )::text;
  "
}

BEFORE_COUNTS="$(snapshot_counts)"
rm -f "$OUT_DIR"/*.sql.json "$OUT_DIR"/summary.json "$VER_DIR"/*

CASES="
01-keyset-pagination|read
02-filter-date-bin-gapfill|read
03-width-bucket-distribution|read
04-lateral-top-orders|read
05-recursive-cte-cycle|read
06-distinct-on-latest|read
07-jsonb-path-gin|read
08-upsert-returning-old-new|rollback-dml
"

FIRST_CASE=1
CASES_JSON=""

for entry in $CASES; do
  id="${entry%%|*}"
  mode="${entry##*|}"
  sql_file="input/${id}.sql"
  base_name="${id}.sql"
  out_file="$OUT_DIR/${base_name}.json"
  plan_text_file="$VER_DIR/${base_name}.plan.txt"
  plan_json_file="$VER_DIR/${base_name}.plan.json"

  echo "执行 ${base_name}……"
  raw_sql="$(sed '/^[[:space:]]*--/d' "$sql_file" | sed 's/;[[:space:]]*$//')"

  if [ "$mode" = "rollback-dml" ]; then
    psql -h 127.0.0.1 -U "$PGUSER" -d "$PGDB" -v ON_ERROR_STOP=1 -Atq >"$VER_DIR/${base_name}.raw.out" <<SQL
SET TIME ZONE 'UTC';
BEGIN;
WITH __dml AS (
$raw_sql
)
SELECT COALESCE(jsonb_pretty(jsonb_agg(to_jsonb(__dml))), '[]') FROM __dml;
ROLLBACK;
SQL
    # Strip BEGIN and ROLLBACK status lines if any (-q suppresses command tags!)
    cat "$VER_DIR/${base_name}.raw.out" >"$out_file"
    rm -f "$VER_DIR/${base_name}.raw.out"

    psql -h 127.0.0.1 -U "$PGUSER" -d "$PGDB" -v ON_ERROR_STOP=1 -Atq >"$plan_text_file" <<SQL
SET TIME ZONE 'UTC';
BEGIN;
EXPLAIN (ANALYZE, BUFFERS)
$raw_sql;
ROLLBACK;
SQL

    psql -h 127.0.0.1 -U "$PGUSER" -d "$PGDB" -v ON_ERROR_STOP=1 -Atq >"$plan_json_file" <<SQL
SET TIME ZONE 'UTC';
BEGIN;
EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON)
$raw_sql;
ROLLBACK;
SQL
  else
    psql -h 127.0.0.1 -U "$PGUSER" -d "$PGDB" -v ON_ERROR_STOP=1 -Atq >"$out_file" <<SQL
SET TIME ZONE 'UTC';
SELECT COALESCE(jsonb_pretty(jsonb_agg(to_jsonb(__q))), '[]')
FROM (
$raw_sql
) AS __q;
SQL

    psql -h 127.0.0.1 -U "$PGUSER" -d "$PGDB" -v ON_ERROR_STOP=1 -Atq >"$plan_text_file" <<SQL
SET TIME ZONE 'UTC';
EXPLAIN (ANALYZE, BUFFERS)
$raw_sql;
SQL

    psql -h 127.0.0.1 -U "$PGUSER" -d "$PGDB" -v ON_ERROR_STOP=1 -Atq >"$plan_json_file" <<SQL
SET TIME ZONE 'UTC';
EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON)
$raw_sql;
SQL
  fi

  in_sha="$(sha256sum "$sql_file" | awk '{print $1}')"
  out_sha="$(sha256sum "$out_file" | awk '{print $1}')"
  plan_sha="$(sha256sum "$plan_text_file" | awk '{print $1}')"

  # Use PostgreSQL JSONB engine itself to extract execution metadata from EXPLAIN FORMAT JSON
  exec_meta="$(psql -h 127.0.0.1 -U "$PGUSER" -d "$PGDB" -v ON_ERROR_STOP=1 -Atq <<SQL
WITH raw_plan AS (
  SELECT \$__plan__\$
$(cat "$plan_json_file")
\$__plan__\$::jsonb -> 0 AS root
),
nodes AS (
  SELECT jsonb_path_query(root, '\$.Plan.** ? (@."Node Type" != null)') AS node
  FROM raw_plan
),
node_list AS (
  SELECT string_agg(
    CASE
      WHEN node ? 'Index Name' THEN (node->>'Node Type') || '(' || (node->>'Index Name') || ')'
      ELSE node->>'Node Type'
    END,
    ' ← '
  ) AS chain
  FROM (SELECT DISTINCT ON (ord) node FROM (SELECT node, row_number() OVER () AS ord FROM nodes) s ORDER BY ord LIMIT 4) t
)
SELECT json_build_object(
  'durationMs', round(COALESCE((root->>'Execution Time')::numeric, 0), 3),
  'summary', (SELECT chain FROM node_list) || ' · 缓存命中 ' || round(COALESCE((root->'Plan'->>'Shared Hit Blocks')::numeric, 0))::bigint || ' 块',
  'metrics', json_build_array(
    json_build_object('label', '返回行数', 'value', round(COALESCE((root->'Plan'->>'Actual Rows')::numeric, 0))::bigint, 'unit', 'rows'),
    json_build_object('label', 'Shared Hit', 'value', round(COALESCE((root->'Plan'->>'Shared Hit Blocks')::numeric, 0))::bigint, 'unit', 'blocks'),
    json_build_object('label', 'Shared Read', 'value', round(COALESCE((root->'Plan'->>'Shared Read Blocks')::numeric, 0))::bigint, 'unit', 'blocks'),
    json_build_object('label', '规划耗时', 'value', round(COALESCE((root->>'Planning Time')::numeric, 0), 3), 'unit', 'ms')
  )
)::text
FROM raw_plan;
SQL
)"

  case_obj="$(psql -h 127.0.0.1 -U "$PGUSER" -d "$PGDB" -v ON_ERROR_STOP=1 -Atq <<SQL
SELECT json_build_object(
  'id', '$id',
  'input', '$base_name',
  'status', 'passed',
  'inputSha256', '$in_sha',
  'output', '${base_name}.json',
  'outputSha256', '$out_sha',
  'planOutput', '.verification/${base_name}.plan.txt',
  'planFormat', 'text',
  'planSha256', '$plan_sha',
  'execution', \$__exec__\$$exec_meta\$__exec__\$::json
)::text;
SQL
)"

  if [ "$FIRST_CASE" -eq 1 ]; then
    CASES_JSON="$case_obj"
    FIRST_CASE=0
  else
    CASES_JSON="${CASES_JSON},${case_obj}"
  fi
done

AFTER_COUNTS="$(snapshot_counts)"
if [ "$BEFORE_COUNTS" != "$AFTER_COUNTS" ]; then
  echo "种子数据在执行前后发生变化，校验失败！" >&2
  exit 1
fi

GENERATED_AT="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
psql -h 127.0.0.1 -U "$PGUSER" -d "$PGDB" -v ON_ERROR_STOP=1 -Atq >"$OUT_DIR/summary.json" <<SQL
SELECT jsonb_pretty(jsonb_build_object(
  'schemaVersion', 1,
  'runId', '$RUN_ID',
  'generatedAt', '$GENERATED_AT',
  'status', 'completed',
  'metaSha256', '$META_SHA',
  'runnerSha256', '$RUNNER_SHA',
  'seedSha256', '$SEED_SHA',
  'database', jsonb_build_object(
    'engine', 'PostgreSQL ' || '$PG_VERSION' || ' · psql ' || '$PSQL_VERSION',
    'version', '$PG_VERSION',
    'clientVersion', '$PSQL_VERSION',
    'before', '$BEFORE_COUNTS'::jsonb,
    'after', '$AFTER_COUNTS'::jsonb,
    'sampleCountsUnchanged', true
  ),
  'counts', jsonb_build_object('passed', 8, 'failed', 0, 'skipped', 0, 'not-run', 0),
  'cases', '[$CASES_JSON]'::jsonb
));
SQL

echo "{\"status\":\"completed\",\"engine\":\"PostgreSQL ${PG_VERSION}\",\"passed\":8}"
