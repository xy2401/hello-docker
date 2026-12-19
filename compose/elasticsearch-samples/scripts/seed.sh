#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
ES_URL="http://127.0.0.1:9200"

echo "等待 Elasticsearch 9.1.3 就绪（最多 90 秒）……"
for ((i = 0; i < 90; i++)); do
  if curl -fsS "${ES_URL}/_cluster/health" >/dev/null 2>&1; then
    break
  fi
  if (( i == 89 )); then
    echo "Elasticsearch 未能在 90 秒内就绪" >&2
    exit 1
  fi
  sleep 1
done

echo "初始化 Elasticsearch 9.1.3 catalog_orders 显式 Mapping 与确定性种子文档……"
curl -fsS -X DELETE "${ES_URL}/catalog_orders" >/dev/null 2>&1 || true

curl -fsS -X PUT "${ES_URL}/catalog_orders" -H 'Content-Type: application/json' -d '{
  "settings": {
    "number_of_shards": 1,
    "number_of_replicas": 0
  },
  "mappings": {
    "dynamic": "strict",
    "properties": {
      "order_id": { "type": "keyword" },
      "customer_id": { "type": "keyword" },
      "category": { "type": "keyword" },
      "status": { "type": "keyword" },
      "title": { "type": "text" },
      "summary": { "type": "text" },
      "trace_path": { "type": "wildcard" },
      "price": { "type": "double" },
      "created_at": { "type": "date" },
      "labels": { "type": "flattened" },
      "reviews": {
        "type": "nested",
        "properties": {
          "reviewer": { "type": "keyword" },
          "rating": { "type": "integer" },
          "verified": { "type": "boolean" }
        }
      }
    }
  }
}' >/dev/null

# 故意留空 00:45 ~ 01:00 时间桶以验证 date_histogram 空桶补 0；
# ORD-0004 故意构造跨元素假阳性（一条 5 星未验真 + 一条 2 星已验真）以验证 nested 同元素约束
curl -fsS -X POST "${ES_URL}/catalog_orders/_bulk?refresh=true" -H 'Content-Type: application/x-ndjson' --data-binary @- >/dev/null <<'NDJSON'
{"index":{"_id":"ORD-0001"}}
{"order_id":"ORD-0001","customer_id":"CUST-01","category":"database","status":"PAID","title":"Distributed SQL Router","summary":"Low latency query routing and connection pooling","trace_path":"/svc/gateway/router/v1","price":180.0,"created_at":"2026-10-01T00:05:00Z","labels":{"env":"prod","tenant_tier":"standard","region":"cn-east"},"reviews":[{"reviewer":"u-101","rating":4,"verified":true}]}
{"index":{"_id":"ORD-0002"}}
{"order_id":"ORD-0002","customer_id":"CUST-02","category":"database","status":"PAID","title":"Transactional Outbox Engine","summary":"Reliable distributed transaction retry outbox worker for payment events","trace_path":"/svc/payment/checkout/retry/v2","price":620.0,"created_at":"2026-10-01T00:10:00Z","labels":{"env":"prod","tenant_tier":"enterprise","region":"cn-east"},"reviews":[{"reviewer":"u-102","rating":5,"verified":true},{"reviewer":"u-103","rating":4,"verified":true}]}
{"index":{"_id":"ORD-0003"}}
{"order_id":"ORD-0003","customer_id":"CUST-03","category":"observability","status":"FAILED","title":"Log Collector Agent","summary":"Lightweight container log shipping collector","trace_path":"/svc/ingest/logs/v1","price":95.0,"created_at":"2026-10-01T00:16:00Z","labels":{"env":"staging","tenant_tier":"standard","region":"cn-north"},"reviews":[]}
{"index":{"_id":"ORD-0004"}}
{"order_id":"ORD-0004","customer_id":"CUST-04","category":"storage","status":"PAID","title":"NVMe Cache Tier","summary":"Block level read cache for hot shards","trace_path":"/svc/storage/cache/v1","price":430.0,"created_at":"2026-10-01T00:22:00Z","labels":{"env":"prod","tenant_tier":"standard","region":"ap-sg"},"reviews":[{"reviewer":"u-104","rating":5,"verified":false},{"reviewer":"u-105","rating":2,"verified":true}]}
{"index":{"_id":"ORD-0005"}}
{"order_id":"ORD-0005","customer_id":"CUST-02","category":"security","status":"PAID","title":"Zero Trust KMS Proxy","summary":"Hardware backed key rotation and envelope encryption","trace_path":"/svc/sec/kms/v2","price":780.0,"created_at":"2026-10-01T00:28:00Z","labels":{"env":"prod","tenant_tier":"enterprise","region":"cn-north"},"reviews":[{"reviewer":"u-106","rating":4,"verified":true}]}
{"index":{"_id":"ORD-0006"}}
{"order_id":"ORD-0006","customer_id":"CUST-05","category":"observability","status":"PAID","title":"OpenTelemetry Trace Sampler","summary":"Tail based trace sampling with distributed transaction correlation","trace_path":"/svc/obs/checkout/retry/sampler","price":340.0,"created_at":"2026-10-01T00:34:00Z","labels":{"env":"prod","tenant_tier":"enterprise","region":"ap-sg"},"reviews":[{"reviewer":"u-107","rating":5,"verified":true}]}
{"index":{"_id":"ORD-0007"}}
{"order_id":"ORD-0007","customer_id":"CUST-06","category":"storage","status":"FAILED","title":"Object Cold Archiver","summary":"Lifecycle archival policy worker","trace_path":"/svc/storage/archive/v1","price":150.0,"created_at":"2026-10-01T00:40:00Z","labels":{"env":"dev","tenant_tier":"free","region":"cn-east"},"reviews":[]}
{"index":{"_id":"ORD-0008"}}
{"order_id":"ORD-0008","customer_id":"CUST-07","category":"database","status":"PAID","title":"Columnar Vector Executor","summary":"SIMD accelerated analytical aggregation engine","trace_path":"/svc/olap/vector/v3","price":890.0,"created_at":"2026-10-01T01:02:00Z","labels":{"env":"prod","tenant_tier":"enterprise","region":"cn-east"},"reviews":[{"reviewer":"u-108","rating":5,"verified":true}]}
{"index":{"_id":"ORD-0009"}}
{"order_id":"ORD-0009","customer_id":"CUST-01","category":"security","status":"PAID","title":"WAF Bot Shield","summary":"Edge request signature verification middleware","trace_path":"/svc/edge/waf/v1","price":260.0,"created_at":"2026-10-01T01:06:00Z","labels":{"env":"prod","tenant_tier":"standard","region":"cn-east"},"reviews":[{"reviewer":"u-109","rating":3,"verified":true}]}
{"index":{"_id":"ORD-0010"}}
{"order_id":"ORD-0010","customer_id":"CUST-08","category":"storage","status":"PAID","title":"Raft Snapshot Replicator","summary":"Consistent cross zone snapshot replication","trace_path":"/svc/storage/raft/v2","price":540.0,"created_at":"2026-10-01T01:10:00Z","labels":{"env":"prod","tenant_tier":"standard","region":"cn-north"},"reviews":[]}
{"index":{"_id":"ORD-0011"}}
{"order_id":"ORD-0011","customer_id":"CUST-09","category":"observability","status":"PAID","title":"SLO Burn Rate Alerter","summary":"Multi window error budget burn rate detector","trace_path":"/svc/obs/slo/v1","price":210.0,"created_at":"2026-10-01T01:14:00Z","labels":{"env":"staging","tenant_tier":"enterprise","region":"cn-east"},"reviews":[{"reviewer":"u-110","rating":4,"verified":false}]}
{"index":{"_id":"ORD-0012"}}
{"order_id":"ORD-0012","customer_id":"CUST-03","category":"database","status":"PAID","title":"Saga Compensation Coordinator","summary":"Idempotent distributed transaction retry and saga rollback orchestrator","trace_path":"/svc/order/checkout/retry/saga","price":510.0,"created_at":"2026-10-01T01:18:00Z","labels":{"env":"prod","tenant_tier":"enterprise","region":"cn-north"},"reviews":[{"reviewer":"u-111","rating":5,"verified":true}]}
{"index":{"_id":"ORD-0013"}}
{"order_id":"ORD-0013","customer_id":"CUST-10","category":"security","status":"FAILED","title":"Audit Trail Signer","summary":"Tamper evident hash chain logger","trace_path":"/svc/sec/audit/v1","price":190.0,"created_at":"2026-10-01T01:24:00Z","labels":{"env":"prod","tenant_tier":"standard","region":"ap-sg"},"reviews":[]}
{"index":{"_id":"ORD-0014"}}
{"order_id":"ORD-0014","customer_id":"CUST-04","category":"observability","status":"PAID","title":"Continuous eBPF Profiler","summary":"Zero instrumentation kernel and JVM flamegraph collector","trace_path":"/svc/obs/ebpf/v2","price":670.0,"created_at":"2026-10-01T01:32:00Z","labels":{"env":"prod","tenant_tier":"standard","region":"cn-east"},"reviews":[{"reviewer":"u-112","rating":4,"verified":true}]}
{"index":{"_id":"ORD-0015"}}
{"order_id":"ORD-0015","customer_id":"CUST-05","category":"database","status":"PAID","title":"CDC Binlog Streamer","summary":"Real time schema aware change data capture connector","trace_path":"/svc/cdc/binlog/v2","price":390.0,"created_at":"2026-10-01T01:10:00Z","labels":{"env":"prod","tenant_tier":"standard","region":"cn-east"},"reviews":[]}
{"index":{"_id":"ORD-0016"}}
{"order_id":"ORD-0016","customer_id":"CUST-11","category":"storage","status":"PAID","title":"Erasure Coding Engine","summary":"Reed Solomon parity striping for petabyte clusters","trace_path":"/svc/storage/ec/v1","price":720.0,"created_at":"2026-10-01T01:48:00Z","labels":{"env":"prod","tenant_tier":"enterprise","region":"cn-east"},"reviews":[{"reviewer":"u-113","rating":5,"verified":false}]}
NDJSON

curl -fsS -X POST "${ES_URL}/catalog_orders/_flush" >/dev/null
curl -fsS -X POST "${ES_URL}/catalog_orders/_refresh" >/dev/null

echo "Elasticsearch 9.1.3 种子文档与倒排段准备完成。"
