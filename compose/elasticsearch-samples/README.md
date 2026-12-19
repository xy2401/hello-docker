# Elasticsearch 9.1 JSON DSL 检索聚合与 Profile 剖析示例

本目录使用官方 `docker.elastic.co/elasticsearch/elasticsearch:9.1.3` 单节点容器实测 8 类高频 JSON DSL 查询（含 `search_after`、`date_histogram` + `cardinality`、`top_hits`、`collapse`、`nested`、`flattened` 及 `wildcard` + `match` BM25），并采集 `"profile": true` 分片级 Lucene 算子耗时分解。

## 复现步骤

```bash
docker compose up -d
docker exec hello-docker-elasticsearch bash /workspace/scripts/seed.sh
docker exec hello-docker-elasticsearch bash /workspace/scripts/run.sh
node scripts/summarize.mjs
docker compose down -v
```
