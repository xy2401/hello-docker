#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
CYPHER=(cypher-shell -u neo4j -p 'Hello_sql_2026!')

echo "等待 Neo4j 2025.08 就绪（最多 90 秒）……"
for ((i = 0; i < 90; i++)); do
  if "${CYPHER[@]}" "RETURN 1;" >/dev/null 2>&1; then
    break
  fi
  if (( i == 89 )); then
    echo "Neo4j 2025.08 未能在 90 秒内就绪" >&2
    exit 1
  fi
  sleep 1
done

echo "初始化 Neo4j 2025.08 约束、RANGE/TEXT 索引与确定性图种子数据……"
"${CYPHER[@]}" <<'CYPHER' >/dev/null
MATCH (n) DETACH DELETE n;

CREATE CONSTRAINT cust_id_uniq IF NOT EXISTS FOR (c:Customer) REQUIRE c.customer_id IS UNIQUE;
CREATE CONSTRAINT order_id_uniq IF NOT EXISTS FOR (o:Order) REQUIRE o.order_id IS UNIQUE;
CREATE CONSTRAINT svc_id_uniq IF NOT EXISTS FOR (s:Service) REQUIRE s.service_id IS UNIQUE;
CREATE CONSTRAINT prod_sku_uniq IF NOT EXISTS FOR (p:Product) REQUIRE p.sku IS UNIQUE;
CREATE CONSTRAINT cat_code_uniq IF NOT EXISTS FOR (cat:Category) REQUIRE cat.code IS UNIQUE;

CREATE RANGE INDEX idx_order_status_created_id IF NOT EXISTS
FOR (o:Order) ON (o.status, o.created_at, o.order_id);

CREATE RANGE INDEX idx_event_ts IF NOT EXISTS
FOR (e:ApiEvent) ON (e.ts);

CREATE TEXT INDEX idx_product_title_text IF NOT EXISTS
FOR (p:Product) ON (p.title);

CALL db.awaitIndexes(60);

CREATE
  (c1:Customer {customer_id: 'CUST-01', name: '林知夏', tier: 'vip'}),
  (c2:Customer {customer_id: 'CUST-02', name: '周叙白', tier: 'vip'}),
  (c3:Customer {customer_id: 'CUST-03', name: '陈予安', tier: 'standard'}),

  (o1:Order {order_id: 'ORD-0001', customer_id: 'CUST-01', status: 'PAID', amount: 520, created_at: '2026-10-01T00:05:00Z', coupon_code: 'SAVE20'}),
  (o2:Order {order_id: 'ORD-0002', customer_id: 'CUST-02', status: 'PAID', amount: 680, created_at: '2026-10-01T00:12:00Z'}),
  (o3:Order {order_id: 'ORD-0003', customer_id: 'CUST-03', status: 'FAILED', amount: 150, created_at: '2026-10-01T00:18:00Z'}),
  (o4:Order {order_id: 'ORD-0004', customer_id: 'CUST-01', status: 'PAID', amount: 890, created_at: '2026-10-01T00:22:00Z', coupon_code: 'VIP100'}),
  (o5:Order {order_id: 'ORD-0005', customer_id: 'CUST-01', status: 'PAID', amount: 310, created_at: '2026-10-01T00:28:00Z'}),
  (o6:Order {order_id: 'ORD-0006', customer_id: 'CUST-02', status: 'PAID', amount: 940, created_at: '2026-10-01T00:34:00Z', coupon_code: 'ANNUAL50'}),
  (o7:Order {order_id: 'ORD-0007', customer_id: 'CUST-02', status: 'PAID', amount: 410, created_at: '2026-10-01T00:41:00Z'}),
  (o8:Order {order_id: 'ORD-0008', customer_id: 'CUST-03', status: 'PAID', amount: 260, created_at: '2026-10-01T00:48:00Z'}),
  (o9:Order {order_id: 'ORD-0009', customer_id: 'CUST-01', status: 'PAID', amount: 760, created_at: '2026-10-01T00:50:00Z', coupon_code: 'SAVE20'}),
  (o10:Order {order_id: 'ORD-0010', customer_id: 'CUST-02', status: 'PAID', amount: 1080, created_at: '2026-10-01T01:05:00Z'}),

  (c1)-[:PLACED]->(o1),
  (c2)-[:PLACED]->(o2),
  (c3)-[:PLACED]->(o3),
  (c1)-[:PLACED]->(o4),
  (c1)-[:PLACED]->(o5),
  (c2)-[:PLACED]->(o6),
  (c2)-[:PLACED]->(o7),
  (c3)-[:PLACED]->(o8),
  (c1)-[:PLACED]->(o9),
  (c2)-[:PLACED]->(o10),

  (e1:ApiEvent {event_id: 'EV-01', ts: '2026-10-01T00:03:00Z', status_code: 200, client_id: 'cli-1'}),
  (e2:ApiEvent {event_id: 'EV-02', ts: '2026-10-01T00:09:00Z', status_code: 502, client_id: 'cli-2'}),
  (e3:ApiEvent {event_id: 'EV-03', ts: '2026-10-01T00:19:00Z', status_code: 200, client_id: 'cli-1'}),
  (e4:ApiEvent {event_id: 'EV-04', ts: '2026-10-01T00:24:00Z', status_code: 200, client_id: 'cli-3'}),
  (e5:ApiEvent {event_id: 'EV-05', ts: '2026-10-01T00:35:00Z', status_code: 504, client_id: 'cli-2'}),
  (e6:ApiEvent {event_id: 'EV-06', ts: '2026-10-01T01:02:00Z', status_code: 200, client_id: 'cli-4'}),
  (e7:ApiEvent {event_id: 'EV-07', ts: '2026-10-01T01:11:00Z', status_code: 200, client_id: 'cli-1'}),

  (catDb:Category {code: 'database', title: '分布式数据库'}),
  (catObs:Category {code: 'observability', title: '可观测性平台'}),
  (catSec:Category {code: 'security', title: '零信任安全'}),

  (p1:Product {sku: 'PRD-DB-01', title: 'Distributed Graph Engine', revenue: 18500}),
  (p2:Product {sku: 'PRD-DB-02', title: 'Distributed Consensus KV', revenue: 14200}),
  (p3:Product {sku: 'PRD-DB-03', title: 'Embedded Columnar Store', revenue: 9800}),
  (p4:Product {sku: 'PRD-OBS-01', title: 'Distributed Trace Collector', revenue: 12600}),
  (p5:Product {sku: 'PRD-OBS-02', title: 'Log Pipeline Router', revenue: 8900}),
  (p6:Product {sku: 'PRD-SEC-01', title: 'ZeroTrust Identity Mesh', revenue: 15400}),
  (p7:Product {sku: 'PRD-SEC-02', title: 'Hardware KMS Vault', revenue: 11300}),

  (p1)-[:IN_CATEGORY]->(catDb),
  (p2)-[:IN_CATEGORY]->(catDb),
  (p3)-[:IN_CATEGORY]->(catDb),
  (p4)-[:IN_CATEGORY]->(catObs),
  (p5)-[:IN_CATEGORY]->(catObs),
  (p6)-[:IN_CATEGORY]->(catSec),
  (p7)-[:IN_CATEGORY]->(catSec),

  (c1)-[:SUBSCRIBED {plan_year: 2026, renew_count: 2, updated_at: '2026-09-15T00:00:00Z'}]->(p1),

  (sGw:Service {service_id: 'svc-api-gateway', tier: 'edge'}),
  (sAuth:Service {service_id: 'svc-auth', tier: 'core'}),
  (sChk:Service {service_id: 'svc-checkout', tier: 'core'}),
  (sPay:Service {service_id: 'svc-payment', tier: 'core'}),
  (sRisk:Service {service_id: 'svc-risk-engine', tier: 'domain'}),
  (sLedger:Service {service_id: 'svc-ledger-db', tier: 'storage'}),

  (sGw)-[:DEPENDS_ON {p99_ms: 4}]->(sAuth),
  (sGw)-[:DEPENDS_ON {p99_ms: 7}]->(sChk),
  (sChk)-[:DEPENDS_ON {p99_ms: 12}]->(sPay),
  (sChk)-[:DEPENDS_ON {p99_ms: 18}]->(sRisk),
  (sRisk)-[:DEPENDS_ON {p99_ms: 9}]->(sPay),
  (sPay)-[:DEPENDS_ON {p99_ms: 6}]->(sLedger),
  (sAuth)-[:DEPENDS_ON {p99_ms: 3}]->(sGw);
CYPHER

echo "Neo4j 2025.08 图种子数据与索引准备完成。"
