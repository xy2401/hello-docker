#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
COUCH_URL="http://127.0.0.1:5984"
AUTH=(-u "hello:Hello_sql_2026!")

echo "等待 Apache CouchDB 3.5 就绪（最多 90 秒）……"
for ((i = 0; i < 90; i++)); do
  if curl -fsS "${AUTH[@]}" "${COUCH_URL}/_up" >/dev/null 2>&1; then
    break
  fi
  if (( i == 89 )); then
    echo "Apache CouchDB 3.5 未能在 90 秒内就绪" >&2
    exit 1
  fi
  sleep 1
done

echo "初始化 CouchDB 3.5 系统库与 shop_lab 确定性种子文档、Mango 索引及 MapReduce 视图……"
curl -fsS "${AUTH[@]}" -X PUT "${COUCH_URL}/_users" >/dev/null 2>&1 || true
curl -fsS "${AUTH[@]}" -X PUT "${COUCH_URL}/_replicator" >/dev/null 2>&1 || true

curl -fsS "${AUTH[@]}" -X DELETE "${COUCH_URL}/shop_lab" >/dev/null 2>&1 || true
curl -fsS "${AUTH[@]}" -X PUT "${COUCH_URL}/shop_lab" >/dev/null

curl -fsS "${AUTH[@]}" -X POST "${COUCH_URL}/shop_lab/_bulk_docs" \
  -H 'Content-Type: application/json' \
  --data-binary @- >/dev/null <<'JSON'
{
  "docs": [
    {
      "_id": "CUST-01",
      "doc_type": "customer",
      "name": "林知夏",
      "tier": "enterprise",
      "coupon_code": "SAVE20",
      "null_semantics_note": "非空优惠码字符串"
    },
    {
      "_id": "CUST-02",
      "doc_type": "customer",
      "name": "周叙白",
      "tier": "vip",
      "coupon_code": null,
      "null_semantics_note": "显式写入 JSON null"
    },
    {
      "_id": "CUST-03",
      "doc_type": "customer",
      "name": "陈予安",
      "tier": "standard",
      "coupon_code": "",
      "null_semantics_note": "空字符串 \"\"（不等价于 null）"
    },
    {
      "_id": "CUST-04",
      "doc_type": "customer",
      "name": "许清嘉",
      "tier": "vip",
      "null_semantics_note": "完全省略 coupon_code 字段（$exists: false）"
    },
    {
      "_id": "ORD-0001",
      "doc_type": "order",
      "customer_id": "CUST-01",
      "category": "database",
      "region": "cn-east",
      "status": "PAID",
      "amount": 520,
      "created_at": "2026-10-01T00:05:00Z",
      "bucket_15m": "2026-10-01T00:00:00Z",
      "tags": ["vip", "annual", "ha"],
      "items": [
        { "sku": "DB-RAFT-01", "category": "database", "qty": 2, "unit_price": 260 }
      ]
    },
    {
      "_id": "ORD-0002",
      "doc_type": "order",
      "customer_id": "CUST-02",
      "category": "database",
      "region": "cn-south",
      "status": "PAID",
      "amount": 680,
      "created_at": "2026-10-01T00:12:00Z",
      "bucket_15m": "2026-10-01T00:00:00Z",
      "tags": ["vip", "annual"],
      "items": [
        { "sku": "DB-MVCC-02", "category": "database", "qty": 2, "unit_price": 340 }
      ]
    },
    {
      "_id": "ORD-0003",
      "doc_type": "order",
      "customer_id": "CUST-03",
      "category": "observability",
      "region": "cn-north",
      "status": "FAILED",
      "amount": 150,
      "created_at": "2026-10-01T00:18:00Z",
      "bucket_15m": "2026-10-01T00:15:00Z",
      "tags": ["trial"],
      "items": [
        { "sku": "OBS-LOG-01", "category": "observability", "qty": 1, "unit_price": 150 }
      ]
    },
    {
      "_id": "ORD-0004",
      "doc_type": "order",
      "customer_id": "CUST-04",
      "category": "database",
      "region": "cn-east",
      "status": "PAID",
      "amount": 390,
      "created_at": "2026-10-01T00:22:00Z",
      "bucket_15m": "2026-10-01T00:15:00Z",
      "tags": ["vip"],
      "items": [
        { "sku": "DB-MINI-01", "category": "database", "qty": 3, "unit_price": 80 },
        { "sku": "SEC-CERT-01", "category": "security", "qty": 1, "unit_price": 150 }
      ]
    },
    {
      "_id": "ORD-0005",
      "doc_type": "order",
      "customer_id": "CUST-01",
      "category": "observability",
      "region": "cn-east",
      "status": "PAID",
      "amount": 240,
      "created_at": "2026-10-01T00:25:00Z",
      "bucket_15m": "2026-10-01T00:15:00Z",
      "tags": ["annual"],
      "items": [
        { "sku": "OBS-APM-02", "category": "observability", "qty": 2, "unit_price": 120 }
      ]
    },
    {
      "_id": "ORD-0006",
      "doc_type": "order",
      "customer_id": "CUST-02",
      "category": "security",
      "region": "cn-south",
      "status": "PAID",
      "amount": 860,
      "created_at": "2026-10-01T00:31:00Z",
      "bucket_15m": "2026-10-01T00:30:00Z",
      "tags": ["vip", "annual", "zero-trust"],
      "items": [
        { "sku": "SEC-WAF-01", "category": "security", "qty": 2, "unit_price": 430 }
      ]
    },
    {
      "_id": "ORD-0007",
      "doc_type": "order",
      "customer_id": "CUST-04",
      "category": "database",
      "region": "cn-north",
      "status": "PAID",
      "amount": 750,
      "created_at": "2026-10-01T00:38:00Z",
      "bucket_15m": "2026-10-01T00:30:00Z",
      "tags": ["vip", "annual"],
      "items": [
        { "sku": "DB-SHARD-03", "category": "database", "qty": 3, "unit_price": 250 }
      ]
    },
    {
      "_id": "ORD-0008",
      "doc_type": "order",
      "customer_id": "CUST-03",
      "category": "observability",
      "region": "cn-east",
      "status": "PAID",
      "amount": 190,
      "created_at": "2026-10-01T00:49:00Z",
      "bucket_15m": "2026-10-01T00:45:00Z",
      "tags": ["standard"],
      "items": [
        { "sku": "OBS-METRIC-03", "category": "observability", "qty": 1, "unit_price": 190 }
      ]
    },
    {
      "_id": "ORD-0009",
      "doc_type": "order",
      "customer_id": "CUST-01",
      "category": "security",
      "region": "cn-east",
      "status": "REFUNDED",
      "amount": 460,
      "created_at": "2026-10-01T00:54:00Z",
      "bucket_15m": "2026-10-01T00:45:00Z",
      "tags": ["vip"],
      "items": [
        { "sku": "SEC-KMS-02", "category": "security", "qty": 1, "unit_price": 460 }
      ]
    },
    {
      "_id": "ORD-0010",
      "doc_type": "order",
      "customer_id": "CUST-02",
      "category": "database",
      "region": "cn-east",
      "status": "PAID",
      "amount": 920,
      "created_at": "2026-10-01T01:04:00Z",
      "bucket_15m": "2026-10-01T01:00:00Z",
      "tags": ["vip", "annual", "enterprise"],
      "items": [
        { "sku": "DB-CLUSTER-09", "category": "database", "qty": 2, "unit_price": 460 }
      ]
    }
  ]
}
JSON

# 1) 复合顺序 Mango JSON 索引
curl -fsS "${AUTH[@]}" -X POST "${COUCH_URL}/shop_lab/_index" \
  -H 'Content-Type: application/json' \
  -d '{
    "ddoc": "ddoc-orders",
    "name": "idx-type-status-created",
    "type": "json",
    "index": {
      "fields": ["doc_type", "status", "created_at"]
    }
  }' >/dev/null

# 2) partial_filter_selector 稀疏部分索引
curl -fsS "${AUTH[@]}" -X POST "${COUCH_URL}/shop_lab/_index" \
  -H 'Content-Type: application/json' \
  -d '{
    "ddoc": "ddoc-partial-high-value",
    "name": "idx-paid-high-amount",
    "type": "json",
    "index": {
      "fields": ["amount", "created_at"],
      "partial_filter_selector": {
        "doc_type": "order",
        "status": "PAID",
        "amount": { "$gte": 300 }
      }
    }
  }' >/dev/null

# 3) Design Document MapReduce 预聚合视图（内置 Erlang _stats 归约器）
curl -fsS "${AUTH[@]}" -X PUT "${COUCH_URL}/shop_lab/_design/analytics" \
  -H 'Content-Type: application/json' \
  -d '{
    "language": "javascript",
    "views": {
      "sales_by_category_bucket": {
        "map": "function (doc) { if (doc.doc_type === \"order\" && doc.status === \"PAID\") { emit([doc.category, doc.bucket_15m], doc.amount); } }",
        "reduce": "_stats"
      }
    }
  }' >/dev/null

# 预热构建视图 B-Tree
curl -fsS "${AUTH[@]}" "${COUCH_URL}/shop_lab/_design/analytics/_view/sales_by_category_bucket?group=true" >/dev/null

# 初始化隔离的 MVCC 事务演示库 shop_lab_tx（预置已生效幂等单 TX-IDEMPOTENT-01）
curl -fsS "${AUTH[@]}" -X DELETE "${COUCH_URL}/shop_lab_tx" >/dev/null 2>&1 || true
curl -fsS "${AUTH[@]}" -X PUT "${COUCH_URL}/shop_lab_tx" >/dev/null
curl -fsS "${AUTH[@]}" -X PUT "${COUCH_URL}/shop_lab_tx/TX-IDEMPOTENT-01" \
  -H 'Content-Type: application/json' \
  -d '{"event_id":"EVT-9001","tenant":"cn-east","status":"APPLIED","amount":260}' >/dev/null

echo "Apache CouchDB 3.5 种子数据与索引视图准备完成。"
