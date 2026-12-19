#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
ROOT_DIR="$(pwd)"
OUT_DIR="$ROOT_DIR/output"
VER_DIR="$OUT_DIR/.verification"
mkdir -p "$VER_DIR"

RCLI=(redis-cli -h 127.0.0.1 -p 6379)
RUN_ID="$(date -u +%Y%m%dT%H%M%SZ)-$$"
REDIS_VER="$("${RCLI[@]}" INFO server | awk -F: '/^redis_version:/{gsub(/\r/,"",$2); print $2; exit}')"

reset_scratch_keys() {
  "${RCLI[@]}" DEL idem:pay:EVT-9001 stream:audit:quota >/dev/null
  "${RCLI[@]}" HSET quota:tenant:cn-east limit 1000 remaining 500 >/dev/null
}

snapshot_counts() {
  local dbsize rem
  dbsize="$("${RCLI[@]}" DBSIZE | tr -d '\r ')"
  rem="$("${RCLI[@]}" HGET quota:tenant:cn-east remaining | tr -d '\r ')"
  printf '{"dbsize":%s,"cn_east_remaining":%s}' "$dbsize" "$rem"
}

reset_scratch_keys
BEFORE_COUNTS="$(snapshot_counts)"
rm -f "$OUT_DIR"/*.redis.json "$OUT_DIR"/summary.json "$VER_DIR"/*

# 开启 0 微秒级 SLOWLOG 以便精确采集每条指令的服务端真实微秒执行耗时
"${RCLI[@]}" CONFIG SET slowlog-log-slower-than 0 >/dev/null
"${RCLI[@]}" CONFIG SET slowlog-max-len 128 >/dev/null

declare -A TARGET_KEYS=(
  ["01-scan-prefix-type-cursor"]="order:paid:ORD-0001"
  ["02-zrange-byscore-cursor"]="zset:orders:timeline"
  ["03-hash-15m-bucket-gapfill"]="stats:req:20261001"
  ["04-hyperloglog-uv-merge"]="hll:uv:20261001:0000"
  ["05-zinter-weighted-topn"]="zset:rank:sales"
  ["06-json-path-array-filter"]="doc:order:ORD-0001"
  ["07-set-nx-ex-idempotent"]="idem:pay:EVT-9001"
  ["08-eval-lua-quota-stream"]="quota:tenant:cn-east"
)

CASES=(
  "01-scan-prefix-type-cursor"
  "02-zrange-byscore-cursor"
  "03-hash-15m-bucket-gapfill"
  "04-hyperloglog-uv-merge"
  "05-zinter-weighted-topn"
  "06-json-path-array-filter"
  "07-set-nx-ex-idempotent"
  "08-eval-lua-quota-stream"
)

for id in "${CASES[@]}"; do
  in_file="input/${id}.redis"
  raw_steps="$VER_DIR/${id}.steps.jsonl"
  prof_file="$VER_DIR/${id}.profile.json"
  : >"$raw_steps"

  echo "执行 ${id}.redis……"
  "${RCLI[@]}" SLOWLOG RESET >/dev/null

  while IFS= read -r line || [[ -n "$line" ]]; do
    trimmed="$(printf '%s' "$line" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
    [[ -z "$trimmed" || "$trimmed" == \#* ]] && continue
    mapfile -d '' -t args < <(printf '%s\n' "$trimmed" | xargs printf '%s\0')
    reply="$("${RCLI[@]}" --json "${args[@]}")"
    cmd_escaped="$(printf '%s' "$trimmed" | sed 's/\\/\\\\/g; s/"/\\"/g')"
    printf '{"command":"%s","reply":%s}\n' "$cmd_escaped" "$reply" >>"$raw_steps"
  done <"$in_file"

  slow_json="$("${RCLI[@]}" --json SLOWLOG GET 10)"
  tkey="${TARGET_KEYS[$id]}"
  ktype="$("${RCLI[@]}" TYPE "$tkey" | tr -d '\r')"
  kenc="$("${RCLI[@]}" OBJECT ENCODING "$tkey" | tr -d '\r\"')"
  kmem="$("${RCLI[@]}" MEMORY USAGE "$tkey" | tr -d '\r ')"

  cat >"$prof_file" <<EOF
{
  "target_key": "${tkey}",
  "key_type": "${ktype}",
  "object_encoding": "${kenc}",
  "memory_usage_bytes": ${kmem:-0},
  "slowlog_entries": ${slow_json}
}
EOF

  if [[ "$id" == "07-set-nx-ex-idempotent" || "$id" == "08-eval-lua-quota-stream" ]]; then
    reset_scratch_keys
  fi
done

"${RCLI[@]}" CONFIG SET slowlog-log-slower-than 10000 >/dev/null

AFTER_COUNTS="$(snapshot_counts)"
if [[ "$BEFORE_COUNTS" != "$AFTER_COUNTS" ]]; then
  echo "Redis 种子键数量或配额在执行前后发生变化，校验失败！before=${BEFORE_COUNTS} after=${AFTER_COUNTS}" >&2
  exit 1
fi

cat >"$VER_DIR/run-meta.json" <<EOF
{
  "runId": "${RUN_ID}",
  "version": "${REDIS_VER}",
  "before": ${BEFORE_COUNTS},
  "after": ${AFTER_COUNTS}
}
EOF

echo "{\"status\":\"captured\",\"version\":\"${REDIS_VER}\"}"
