# OpenSearch 3.2 JSON DSL 检索聚合与 Profile 剖析示例

本目录使用官方 `opensearchproject/opensearch:3.2.0` 单节点容器实测 8 类 JSON DSL 查询（含 `search_after`、`date_histogram` + `cardinality`、`top_hits`、`collapse`、`nested`、OpenSearch 专属 `flat_object` 及 `wildcard` + `match` BM25），并采集 `"profile": true` 分片级 Lucene 算子微秒分解。

## 复现步骤

```bash
docker compose up -d
docker exec -u root hello-docker-opensearch bash /workspace/scripts/seed.sh
docker exec -u root hello-docker-opensearch bash /workspace/scripts/run.sh
node scripts/summarize.mjs
docker compose down -v
```
