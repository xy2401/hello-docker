#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
ROOT_DIR="$(pwd)"
OUT_DIR="$ROOT_DIR/output"
VER_DIR="$OUT_DIR/.verification"
mkdir -p "$VER_DIR"

VCLI=(valkey-cli -h 127.0.0.1 -p 6379)
RUN_ID="$(date -u +%Y%m%dT%H%M%SZ)-$$"
VALKEY_VER="$("${VCLI[@]}" INFO server | awk -F: '/^valkey_version:/{gsub(/\r/,"",$2); print $2; exit}')"

reset_scratch_state() {
  "${VCLI[@]}" DEL lock:webhook:WH-2026-09 >/dev/null
  "${VCLI[@]}" HPERSIST session:vip:CUST-01 FIELDS 2 otp_token temp_ticket >/dev/null 2>&1 || true
  "${VCLI[@]}" XGROUP DESTROY stream:orders:events cg-billing >/dev/null 2>&1 || true
  "${VCLI[@]}" XGROUP CREATE stream:orders:events cg-billing 0 >/dev/null
}

snapshot_counts() {
  local dbsize slen otp_ttl
  dbsize="$("${VCLI[@]}" DBSIZE | tr -d '\r ')"
  slen="$("${VCLI[@]}" XLEN stream:orders:events | tr -d '\r ')"
  otp_ttl="$("${VCLI[@]}" --json HTTL session:vip:CUST-01 FIELDS 1 otp_token | tr -d '\r []')"
  printf '{"dbsize":%s,"stream_len":%s,"cust01_otp_httl":%s}' "$dbsize" "$slen" "$otp_ttl"
}

reset_scratch_state
BEFORE_COUNTS="$(snapshot_counts)"
rm -f "$OUT_DIR"/*.redis.json "$OUT_DIR"/summary.json "$VER_DIR"/*

# 开启 Valkey 9.0 COMMANDLOG (SLOW) 0 微秒级采样采集精确服务端微秒耗时
"${VCLI[@]}" CONFIG SET commandlog-execution-slower-than 0 >/dev/null

declare -A TARGET_KEYS=(
  ["01-scan-prefix-type-cursor"]="session:vip:CUST-01"
  ["02-zrange-byscore-cursor"]="zset:events:timeline"
  ["03-hexpire-field-level-ttl"]="session:vip:CUST-01"
  ["04-hmget-15m-bucket-gapfill"]="metrics:15m:edge-gw-01"
  ["05-hyperloglog-uv-estimate"]="hll:uv:cn-east"
  ["06-zinter-leaderboard-topn"]="zset:sku:orders"
  ["07-set-nx-ex-get-idempotent"]="lock:webhook:WH-2026-09"
  ["08-xadd-xreadgroup-stream"]="stream:orders:events"
)

CASES=(
  "01-scan-prefix-type-cursor"
  "02-zrange-byscore-cursor"
  "03-hexpire-field-level-ttl"
  "04-hmget-15m-bucket-gapfill"
  "05-hyperloglog-uv-estimate"
  "06-zinter-leaderboard-topn"
  "07-set-nx-ex-get-idempotent"
  "08-xadd-xreadgroup-stream"
)

for id in "${CASES[@]}"; do
  in_file="input/${id}.redis"
  raw_steps="$VER_DIR/${id}.steps.jsonl"
  prof_file="$VER_DIR/${id}.profile.json"
  : >"$raw_steps"

  echo "执行 ${id}.redis……"
  "${VCLI[@]}" COMMANDLOG RESET SLOW >/dev/null

  while IFS= read -r line || [[ -n "$line" ]]; do
    trimmed="$(printf '%s' "$line" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
    [[ -z "$trimmed" || "$trimmed" == \#* ]] && continue
    mapfile -d '' -t args < <(printf '%s\n' "$trimmed" | xargs printf '%s\0')
    reply="$("${VCLI[@]}" --json "${args[@]}")"
    cmd_escaped="$(printf '%s' "$trimmed" | sed 's/\\/\\\\/g; s/"/\\"/g')"
    printf '{"command":"%s","reply":%s}\n' "$cmd_escaped" "$reply" >>"$raw_steps"
  done <"$in_file"

  cmdlog_json="$("${VCLI[@]}" --json COMMANDLOG GET 10 SLOW)"
  tkey="${TARGET_KEYS[$id]}"
  ktype="$("${VCLI[@]}" TYPE "$tkey" | tr -d '\r')"
  kenc="$("${VCLI[@]}" OBJECT ENCODING "$tkey" | tr -d '\r\"')"
  kmem="$("${VCLI[@]}" MEMORY USAGE "$tkey" | tr -d '\r ')"

  cat >"$prof_file" <<EOF
{
  "target_key": "${tkey}",
  "key_type": "${ktype}",
  "object_encoding": "${kenc}",
  "memory_usage_bytes": ${kmem:-0},
  "commandlog_entries": ${cmdlog_json}
}
EOF

  if [[ "$id" == "03-hexpire-field-level-ttl" || "$id" == "07-set-nx-ex-get-idempotent" || "$id" == "08-xadd-xreadgroup-stream" ]]; then
    reset_scratch_state
  fi
done

"${VCLI[@]}" CONFIG SET commandlog-execution-slower-than 10000 >/dev/null

AFTER_COUNTS="$(snapshot_counts)"
if [[ "$BEFORE_COUNTS" != "$AFTER_COUNTS" ]]; then
  echo "Valkey 种子键状态在执行前后发生变化，校验失败！before=${BEFORE_COUNTS} after=${AFTER_COUNTS}" >&2
  exit 1
fi

cat >"$VER_DIR/run-meta.json" <<EOF
{
  "runId": "${RUN_ID}",
  "version": "${VALKEY_VER}",
  "before": ${BEFORE_COUNTS},
  "after": ${AFTER_COUNTS}
}
EOF

echo "{\"status\":\"captured\",\"version\":\"${VALKEY_VER}\"}"
