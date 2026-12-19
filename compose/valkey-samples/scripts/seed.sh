#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
VCLI=(valkey-cli -h 127.0.0.1 -p 6379)

echo "等待 Valkey 9.0 就绪（最多 30 秒）……"
for ((i = 0; i < 30; i++)); do
  if "${VCLI[@]}" PING >/dev/null 2>&1; then
    break
  fi
  if (( i == 29 )); then
    echo "Valkey 9.0 未能在 30 秒内就绪" >&2
    exit 1
  fi
  sleep 1
done

echo "初始化 Valkey 9.0 确定性多结构种子数据（Hash HEXPIRE / ZSet / HLL / Stream 消费组）……"
"${VCLI[@]}" FLUSHALL >/dev/null

# 1) VIP 会话 Hash（含永久字段与待设字段级 TTL 的短期凭证字段）
"${VCLI[@]}" HSET session:vip:CUST-01 user_name "林知夏" tier "enterprise" otp_token "OTP-882910" temp_ticket "TKT-99102" >/dev/null
"${VCLI[@]}" HSET session:vip:CUST-02 user_name "周叙白" tier "vip" otp_token "OTP-441029" temp_ticket "TKT-99105" >/dev/null
"${VCLI[@]}" HSET session:vip:CUST-04 user_name "许清嘉" tier "vip" otp_token "OTP-553011" temp_ticket "TKT-99108" >/dev/null
"${VCLI[@]}" SET session:vip:schema_version "9.0" >/dev/null

# 2) 事件时间轴有序集合
"${VCLI[@]}" ZADD zset:events:timeline \
  1790813100 "EVT-1001" \
  1790813520 "EVT-1002" \
  1790814120 "EVT-1004" \
  1790814300 "EVT-1005" \
  1790814660 "EVT-1006" \
  1790815080 "EVT-1007" \
  1790815200 "EVT-1008" \
  1790816640 "EVT-1010" >/dev/null

# 3) 网关 15 分钟分桶紧凑 listpack Hash（故意缺省 00:45 空白桶）
"${VCLI[@]}" HSET metrics:15m:edge-gw-01 \
  "00:00" 412 \
  "00:15" 365 \
  "00:30" 490 \
  "01:00" 318 \
  "01:15" 205 >/dev/null

# 4) 跨地域 HyperLogLog 独立访客寄存器（u-01 与 u-02 在两地域同时活跃）
"${VCLI[@]}" PFADD hll:uv:cn-east u-01 u-02 u-03 u-04 u-05 u-06 >/dev/null
"${VCLI[@]}" PFADD hll:uv:cn-south u-01 u-02 u-07 u-08 u-09 >/dev/null

# 5) 订单量榜与复购率榜
"${VCLI[@]}" ZADD zset:sku:orders 640 "SKU-VALKEY-HA" 510 "SKU-RDMA-CACHE" 590 "SKU-STREAM-BUS" 220 "SKU-COLD-ARCHIVE" >/dev/null
"${VCLI[@]}" ZADD zset:sku:repurchase 8.5 "SKU-VALKEY-HA" 7.8 "SKU-RDMA-CACHE" 6.4 "SKU-STREAM-BUS" >/dev/null

# 6) 确定性 Stream 事件流与消费组 cg-billing（从 0 起点待拉取）
"${VCLI[@]}" XADD stream:orders:events 1790813100000-0 order_id ORD-0001 status PAID amount 520 >/dev/null
"${VCLI[@]}" XADD stream:orders:events 1790813520000-0 order_id ORD-0002 status PAID amount 680 >/dev/null
"${VCLI[@]}" XADD stream:orders:events 1790814660000-0 order_id ORD-0006 status PAID amount 860 >/dev/null
"${VCLI[@]}" XGROUP CREATE stream:orders:events cg-billing 0 >/dev/null

echo "Valkey 9.0 种子数据初始化完成。"
