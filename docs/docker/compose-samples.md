# Compose 实测实例目录（21 款数据库）

本仓库 `compose/` 目录提供 **21 套**按镜像摘要锁定的数据库 Compose 实例。182 条案例都有实测结果，其中原批次通过 180 条，MongoDB 的 2 条搜索案例在 Atlas Local 中补测通过。

每套实例都包含独立的 `compose.yaml`、`meta.json`、`input/` 纯语句、`scripts/run.sh` 调度脚本以及可追溯的 `output/summary.json` 实测结果与执行计划，支持 Docker 与 Podman 同源运行。

## 以 PostgreSQL 为例

从仓库根目录进入案例目录。各数据库的初始化与采集命令见对应目录中的 `README.md`。

```bash
cd compose/postgres-samples

# 启动锁定镜像的数据库容器
docker compose up -d

# 在容器内执行初始化、真实查询与执行计划采集
docker exec hello-docker-postgres sh /workspace/scripts/seed.sh
docker exec hello-docker-postgres sh /workspace/scripts/run.sh

# 停止并清理容器（保留或按需移除数据卷）
docker compose down
```

::: tip 与 Hello SQL 联动
这 21 套容器的查询结果、耗时与执行计划可在 Hello SQL 各数据库的「示例数据操作」中查看。IndexedDB 与 `*-WASM` 的浏览器实验由 Hello SQL 单独维护。
:::

---

## 单机与企业关系型（5 套）

- **PostgreSQL 18**（[compose/postgres-samples](https://github.com/xy2401/hello-docker/tree/main/compose/postgres-samples)）
  - 锁定镜像：`postgres:18-alpine`（digest 锁定） · 实测 **8 / 8 通过**（`2026-12-19`）
  - 覆盖：行值游标、条件聚合与 `date_bin` 补零、`LATERAL` / `CYCLE` 递归、`JSONB` `@?`、`ON CONFLICT ... RETURNING` 与 `EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON)`。
- **MySQL 8.4 LTS**（[compose/mysql-samples](https://github.com/xy2401/hello-docker/tree/main/compose/mysql-samples)）
  - 锁定镜像：`mysql:8.4` · 实测 **8 / 8 通过**（`2026-12-19`）
  - 覆盖：复合索引游标、窗口与派生表、`JSON_TABLE` / 多值索引、`ON DUPLICATE KEY UPDATE` 与 `EXPLAIN ANALYZE`。
- **MariaDB 11.8 LTS**（[compose/mariadb-samples](https://github.com/xy2401/hello-docker/tree/main/compose/mariadb-samples)）
  - 锁定镜像：`mariadb:11.8` · 实测 **8 / 8 通过**（`2026-12-19`）
  - 覆盖：标准 `FETCH` 分页、`INSERT ... RETURNING` 与 `ANALYZE FORMAT=JSON` 执行计划。
- **SQL Server 2022**（[compose/mssqlserver-samples](https://github.com/xy2401/hello-docker/tree/main/compose/mssqlserver-samples)）
  - 锁定镜像：`mcr.microsoft.com/mssql/server:2022-CU14-ubuntu-22.04` · 实测 **8 / 8 通过**（`2026-12-19`）
  - 覆盖：`OR` 展开游标、`DATE_BUCKET`、`OUTER APPLY` / `OPENJSON`、`MERGE WITH (HOLDLOCK) + OUTPUT` 与 `SET STATISTICS IO, TIME, XML ON`。
- **Oracle AI Database 26ai Free Lite**（[compose/oracle-samples](https://github.com/xy2401/hello-docker/tree/main/compose/oracle-samples)）
  - 锁定镜像：`container-registry.oracle.com/database/free:23.26.4.0-lite` · 实测 **8 / 8 通过**（`2026-12-19`）
  - 覆盖：`WIDTH_BUCKET`、`CONNECT BY NOCYCLE`、`JSON_EXISTS`、`MERGE ... RETURNING` 与 `DBMS_XPLAN.DISPLAY_CURSOR('ALLSTATS LAST')`。

---

## 分布式 NewSQL（2 套）

- **TiDB 8.5 LTS**（[compose/tidb-samples](https://github.com/xy2401/hello-docker/tree/main/compose/tidb-samples)）
  - 锁定镜像：`pingcap/tidb:v8.5.0` · 实测 **8 / 8 通过**（`2026-12-19`）
  - 覆盖：MySQL 协议兼容查询、Coprocessor 下推与 `EXPLAIN ANALYZE`（`actRows` / `cop[tikv]`）。
- **CockroachDB 25.2**（[compose/cockroachdb-samples](https://github.com/xy2401/hello-docker/tree/main/compose/cockroachdb-samples)）
  - 锁定镜像：`cockroachdb/cockroach:v25.2.0` · 实测 **8 / 8 通过**（`2026-12-19`）
  - 覆盖：可串行化强一致 SQL、`AS OF SYSTEM TIME`、原生 `UPSERT ... RETURNING` 与 `EXPLAIN ANALYZE` KV Span 剖析。

---

## 嵌入式、分析 OLAP 与时序（5 套）

- **SQLite 3**（[compose/sqlite-samples](https://github.com/xy2401/hello-docker/tree/main/compose/sqlite-samples)）
  - 锁定基础镜像 `debian:bookworm-slim` · SQLite 3.40.1 实测 **8 / 8 通过**（`2026-12-19`）
  - 首次初始化时，`scripts/seed.sh` 检测到缺少 `sqlite3` 就会通过 APT 联网安装。基础镜像摘要只固定镜像内容，CLI 包版本取决于软件源。离线运行前需预装 CLI。
  - 覆盖：`FILTER`、`json_each`、`ON CONFLICT ... RETURNING`、`FTS5` 与 `EXPLAIN QUERY PLAN`。
- **DuckDB**（[compose/duckdb-samples](https://github.com/xy2401/hello-docker/tree/main/compose/duckdb-samples)）
  - 锁定镜像：`debian:bookworm-slim`（安装 DuckDB CLI） · 实测 **8 / 8 通过**（`2026-12-19`）
  - 覆盖：`time_bucket`、`ASOF JOIN`、`QUALIFY`、`MERGE ... RETURNING merge_action` 与向量化 `EXPLAIN ANALYZE`。
- **ClickHouse 25.8**（[compose/clickhouse-samples](https://github.com/xy2401/hello-docker/tree/main/compose/clickhouse-samples)）
  - 锁定镜像：`clickhouse/clickhouse-server:25.8` · 实测 **8 / 8 通过**（`2026-12-19`）
  - 覆盖：`toStartOfInterval` + `WITH FILL INTERPOLATE`、`LIMIT n BY`、`ReplacingMergeTree` 与 `EXPLAIN PLAN indexes = 1` 颗粒剪枝。
- **TimescaleDB 2.21**（[compose/timescaledb-samples](https://github.com/xy2401/hello-docker/tree/main/compose/timescaledb-samples)）
  - 锁定镜像：`timescale/timescaledb:2.21.0-pg17` · 实测 **8 / 8 通过**（`2026-12-19`）
  - 覆盖：超表 Chunk 裁剪、`time_bucket_gapfill`、`locf()` / `interpolate()` 与 `DISTINCT ON` SkipScan。
- **InfluxDB 2.7**（[compose/influxdb-samples](https://github.com/xy2401/hello-docker/tree/main/compose/influxdb-samples)）
  - 锁定镜像：`influxdb:2.7` · 实测 **8 / 8 通过**（`2026-12-19`）
  - 覆盖：Flux `range` / `filter`、`aggregateWindow`、`pivot` 宽表透视与 `import "profiler"` 算子剖析。

---

## 文档、搜索与图数据库（5 套）

- **MongoDB 8.0**（[compose/mongo-samples](https://github.com/xy2401/hello-docker/tree/main/compose/mongo-samples)）
  - 锁定镜像：`mongo:8.0` · 合计 **22 / 22**（2026-12-19 原批次通过 20 项，2026-12-20 另补测 2 项）
  - WSL 补测使用 Atlas Local 8.0.40 与 MongoDB 官方电影归档。案例 15 在 21,349 条电影记录上执行，案例 16 复用《黑客帝国》的 2048 维剧情向量。精确检索结果通过了 3,403 条向量的逐条余弦复核。见[采集脚本和结果](https://github.com/xy2401/hello-docker/tree/main/compose/mongo-samples/search/official)。
  - 覆盖：官方 MFlix 完整 CRUD、`$lookup`、`$unwind`、`$bucket`、`$text` 与 `explain('executionStats')`。
- **Apache CouchDB 3.5**（[compose/couchdb-samples](https://github.com/xy2401/hello-docker/tree/main/compose/couchdb-samples)）
  - 锁定镜像：`couchdb:3.5` · 实测 **8 / 8 通过**（`2026-12-19`）
  - 覆盖：Mango JSON 查询、MapReduce 视图、`_rev` MVCC 乐观锁与 `/_explain` 剖析。
- **Elasticsearch 9.1**（[compose/elasticsearch-samples](https://github.com/xy2401/hello-docker/tree/main/compose/elasticsearch-samples)）
  - 锁定镜像：`docker.elastic.co/elasticsearch/elasticsearch:9.1.3` · 实测 **8 / 8 通过**（`2026-12-19`）
  - 覆盖：Query DSL、`search_after` + `PIT`、`nested`、`date_histogram`、`doc_as_upsert` 与 `"profile": true`。
- **OpenSearch 3.2**（[compose/opensearch-samples](https://github.com/xy2401/hello-docker/tree/main/compose/opensearch-samples)）
  - 锁定镜像：`opensearchproject/opensearch:3.2.0` · 实测 **8 / 8 通过**（`2026-12-19`）
  - 覆盖：JSON DSL 检索聚合、`flat_object` 与 `"profile": true` Lucene 算子微秒分解。
- **Neo4j 2025.08**（[compose/neo4j-samples](https://github.com/xy2401/hello-docker/tree/main/compose/neo4j-samples)）
  - 锁定镜像：`neo4j:2025.08.0-community` · 实测 **8 / 8 通过**（`2026-12-19`）
  - 覆盖：Cypher 5 模式匹配、可变长路径遍历、`MERGE` 幂等建边与 `PROFILE`（`DB Hits` 算子树）。

---

## 内存键值与分布式宽列（4 套）

- **Redis 8.2**（[compose/redis-samples](https://github.com/xy2401/hello-docker/tree/main/compose/redis-samples)）
  - 锁定镜像：`redis:8.2` · 实测 **8 / 8 通过**（`2026-12-19`）
  - 覆盖：多数据结构查询、原生 JSONPath、Lua 原子脚本、`SLOWLOG` 与 `OBJECT ENCODING` / `MEMORY USAGE`。
- **Valkey 9.0**（[compose/valkey-samples](https://github.com/xy2401/hello-docker/tree/main/compose/valkey-samples)）
  - 锁定镜像：`valkey/valkey:9.0` · 实测 **8 / 8 通过**（`2026-12-19`）
  - 覆盖：`SCAN` 游标、字段级 Hash TTL（`HEXPIRE`）、Stream 消费组与 `COMMANDLOG SLOW` 剖析。
- **Apache Cassandra 5.0**（[compose/cassandra-samples](https://github.com/xy2401/hello-docker/tree/main/compose/cassandra-samples)）
  - 锁定镜像：`cassandra:5.0` · 实测 **8 / 8 通过**（`2026-12-19`）
  - 覆盖：宽列分区建模、SAI 索引、LWT（`IF NOT EXISTS`）与 `TRACING ON` 协调轨迹。
- **ScyllaDB 2025.2**（[compose/scylladb-samples](https://github.com/xy2401/hello-docker/tree/main/compose/scylladb-samples)）
  - 锁定镜像：`scylladb/scylla:2025.2` · 实测 **8 / 8 通过**（`2026-12-19`）
  - 覆盖：Shard-per-Core 宽列查询、`BYPASS CACHE`、本地二级索引与 `[shard 0]` 核级 `TRACING ON`。
