#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
RCLI=(redis-cli -h 127.0.0.1 -p 6379)

echo "等待 Redis 8.2 就绪（最多 30 秒）……"
for ((i = 0; i < 30; i++)); do
  if "${RCLI[@]}" PING >/dev/null 2>&1; then
    break
  fi
  if (( i == 29 )); then
    echo "Redis 8.2 未能在 30 秒内就绪" >&2
    exit 1
  fi
  sleep 1
done

echo "初始化 Redis 8.2 确定性多结构种子数据（Hash / ZSet / HLL / 原生 JSON / Stream）……"
"${RCLI[@]}" FLUSHALL >/dev/null

# 1) 已支付订单与失败订单 Hash 键（供 SCAN MATCH + TYPE hash 演示）
"${RCLI[@]}" HSET order:paid:ORD-0001 customer CUST-01 category database amount 520 region cn-east >/dev/null
"${RCLI[@]}" HSET order:paid:ORD-0002 customer CUST-02 category database amount 680 region cn-south >/dev/null
"${RCLI[@]}" HSET order:paid:ORD-0004 customer CUST-04 category database amount 390 region cn-east >/dev/null
"${RCLI[@]}" HSET order:paid:ORD-0006 customer CUST-02 category security amount 860 region cn-south >/dev/null
"${RCLI[@]}" HSET order:paid:ORD-0007 customer CUST-04 category database amount 750 region cn-north >/dev/null
"${RCLI[@]}" HSET order:failed:ORD-0003 customer CUST-03 category observability amount 150 region cn-north >/dev/null
"${RCLI[@]}" SET order:paid:index_version "v2" >/dev/null

# 2) 时间轴有序集合 zset:orders:timeline（score 为 UTC 秒级时间戳）
"${RCLI[@]}" ZADD zset:orders:timeline \
  1790813100 "ORD-0001" \
  1790813520 "ORD-0002" \
  1790814120 "ORD-0004" \
  1790814300 "ORD-0005" \
  1790814660 "ORD-0006" \
  1790815080 "ORD-0007" \
  1790815200 "ORD-0008" \
  1790816640 "ORD-0010" >/dev/null

# 3) 15 分钟请求分桶 Hash（故意留出 00:45 空白桶不写，保持紧凑 listpack 编码）
"${RCLI[@]}" HSET stats:req:20261001 \
  "00:00" 355 \
  "00:15" 270 \
  "00:30" 354 \
  "01:00" 248 \
  "01:15" 130 >/dev/null

# 4) 三个 15 分钟窗口 HyperLogLog 独立访客寄存器（含跨窗口重复访客 u-01 / u-02）
"${RCLI[@]}" PFADD hll:uv:20261001:0000 u-01 u-02 u-03 u-04 u-05 >/dev/null
"${RCLI[@]}" PFADD hll:uv:20261001:0015 u-01 u-02 u-06 u-07 >/dev/null
"${RCLI[@]}" PFADD hll:uv:20261001:0030 u-03 u-08 u-09 u-10 >/dev/null

# 5) 销量榜与口碑评分榜（供 ZINTER WEIGHTS 1 20 计算综合榜单）
"${RCLI[@]}" ZADD zset:rank:sales 520 "SKU-RAFT-DB" 480 "SKU-KMS-VAULT" 610 "SKU-TRACE-APM" 290 "SKU-LEGACY-LOG" >/dev/null
"${RCLI[@]}" ZADD zset:rank:rating 4.9 "SKU-RAFT-DB" 4.8 "SKU-KMS-VAULT" 4.2 "SKU-TRACE-APM" >/dev/null

# 6) Redis 8.2 原生内置 JSON 文档（ORD-0004 为跨元素凑条件假阳性对照）
"${RCLI[@]}" JSON.SET doc:order:ORD-0001 '$' '{"order_id":"ORD-0001","customer_id":"CUST-01","items":[{"sku":"DB-RAFT-01","qty":2,"unit_price":260}]}' >/dev/null
"${RCLI[@]}" JSON.SET doc:order:ORD-0002 '$' '{"order_id":"ORD-0002","customer_id":"CUST-02","items":[{"sku":"DB-MVCC-02","qty":2,"unit_price":340}]}' >/dev/null
"${RCLI[@]}" JSON.SET doc:order:ORD-0004 '$' '{"order_id":"ORD-0004","customer_id":"CUST-04","items":[{"sku":"DB-MINI-01","qty":3,"unit_price":80},{"sku":"SEC-CERT-01","qty":1,"unit_price":250}]}' >/dev/null

# 7) 租户配额 Hash（供 Lua 原子扣减演示）
"${RCLI[@]}" HSET quota:tenant:cn-east limit 1000 remaining 500 >/dev/null

echo "Redis 8.2 种子数据初始化完成。"
