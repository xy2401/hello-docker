# Apache CouchDB 3.5 Mango 查询、MapReduce 视图与 MVCC 示例

本目录使用官方 `couchdb:3.5` 单节点容器实测 8 类 CouchDB 核心查询与写入模式（Mango 复合 JSON 索引与范围过滤、复合键深分页游标、`null` 与 `$exists` 字段缺失语义区分、数组 `$all`/`$in`、对象数组 `$elemMatch` 同元素约束、`partial_filter_selector` 部分索引、Design Document MapReduce 视图原生 Erlang `_stats` 归约以及 `_bulk_docs` MVCC `_rev` 乐观并发冲突检测），并采集 `/_explain` 与 `execution_stats: true` 指标。

## 复现步骤

```bash
docker compose up -d
docker exec -u root hello-docker-couchdb bash /workspace/scripts/seed.sh
docker exec -u root hello-docker-couchdb bash /workspace/scripts/run.sh
docker exec -u root hello-docker-couchdb chown -R "$(id -u):$(id -g)" /workspace/output
node scripts/summarize.mjs
docker compose down -v
```
