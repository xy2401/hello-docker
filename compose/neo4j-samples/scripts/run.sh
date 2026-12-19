#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
ROOT_DIR="$(pwd)"
OUT_DIR="$ROOT_DIR/output"
VER_DIR="$OUT_DIR/.verification"
mkdir -p "$VER_DIR"

CYPHER=(cypher-shell -u neo4j -p 'Hello_sql_2026!' --format plain)
AUTH_B64="$(printf 'neo4j:Hello_sql_2026!' | base64 | tr -d '\n')"
API_URL="http://127.0.0.1:7474/db/neo4j/query/v2"
RUN_ID="$(date -u +%Y%m%dT%H%M%SZ)-$$"

NEO_VER="$("${CYPHER[@]}" "CALL dbms.components() YIELD versions RETURN versions[0] AS v;" | sed -n '2p' | tr -d '"\r')"

post_cypher_json() {
  local prefix="$1"
  local file="$2"
  local payload_file="$VER_DIR/.tmp-payload.json"
  awk -v pfx="$prefix" '
    !/^[[:space:]]*\/\// {
      lines[++n] = $0
    }
    END {
      full = pfx
      for (i = 1; i <= n; i++) {
        full = full (i > 1 ? "\n" : "") lines[i]
      }
      sub(/;[[:space:]]*$/, "", full)
      gsub(/\\/, "\\\\", full)
      gsub(/"/, "\\\"", full)
      gsub(/\r/, "", full)
      gsub(/\n/, "\\n", full)
      printf "{\"statement\":\"%s\"}\n", full
    }
  ' "$file" >"$payload_file"

  wget -qO- \
    --header="Authorization: Basic ${AUTH_B64}" \
    --header="Content-Type: application/json" \
    --header="Accept: application/json" \
    --post-file="$payload_file" \
    "$API_URL"
  rm -f "$payload_file"
}

restore_merge_seed() {
  "${CYPHER[@]}" "
    MATCH (:Customer {customer_id: 'CUST-01'})-[r:SUBSCRIBED {plan_year: 2026}]->(:Product {sku: 'PRD-DB-01'})
    SET r.renew_count = 2, r.updated_at = '2026-09-15T00:00:00Z';
  " >/dev/null
}

snapshot_counts() {
  local nodes rels renews
  nodes="$("${CYPHER[@]}" "MATCH (n) RETURN count(n) AS c;" | sed -n '2p' | tr -d '\r ')"
  rels="$("${CYPHER[@]}" "MATCH ()-[r]->() RETURN count(r) AS c;" | sed -n '2p' | tr -d '\r ')"
  renews="$("${CYPHER[@]}" "MATCH ()-[r:SUBSCRIBED]->() RETURN coalesce(sum(r.renew_count), 0) AS c;" | sed -n '2p' | tr -d '\r ')"
  printf '{"nodes":%s,"relationships":%s,"subscribed_renew_sum":%s}' "$nodes" "$rels" "$renews"
}

restore_merge_seed
BEFORE_COUNTS="$(snapshot_counts)"
rm -f "$OUT_DIR"/*.cypher.json "$OUT_DIR"/summary.json "$VER_DIR"/*

CASES=(
  "01-range-index-keyset-cursor"
  "02-unwind-time-bucket-gapfill"
  "03-scoped-call-lateral-topn"
  "04-bounded-varlen-dependency"
  "05-shortest-path-routing"
  "06-category-collect-topn"
  "07-text-index-contains-search"
  "08-two-step-merge-idempotent"
)

for id in "${CASES[@]}"; do
  cyp_file="input/${id}.cypher"
  echo "执行 ${id}.cypher……"
  t0_ns="$(date +%s%N)"
  post_cypher_json "PROFILE " "$cyp_file" >"$VER_DIR/${id}.profile.json"
  t1_ns="$(date +%s%N)"
  awk -v a="$t0_ns" -v b="$t1_ns" 'BEGIN { printf "%.3f\n", (b - a) / 1000000 }' >"$VER_DIR/${id}.ms.txt"

  if [[ "$id" == "08-two-step-merge-idempotent" ]]; then
    restore_merge_seed
  fi
done

AFTER_COUNTS="$(snapshot_counts)"
if [[ "$BEFORE_COUNTS" != "$AFTER_COUNTS" ]]; then
  echo "图种子数据在执行前后发生变化，校验失败！before=${BEFORE_COUNTS} after=${AFTER_COUNTS}" >&2
  exit 1
fi

cat >"$VER_DIR/run-meta.json" <<EOF
{
  "runId": "${RUN_ID}",
  "version": "${NEO_VER}",
  "before": ${BEFORE_COUNTS},
  "after": ${AFTER_COUNTS}
}
EOF

echo "{\"status\":\"captured\",\"version\":\"${NEO_VER}\"}"
