# SQLite 3 常用查询与 EXPLAIN QUERY PLAN 示例

本目录基于锁定的 `debian:bookworm-slim` 官方容器运行 `sqlite3 -json`，实测 8 类 SQLite 核心查询（含 `IS NOT DISTINCT FROM`、`FULL OUTER JOIN`、`json_each`、`ON CONFLICT ... RETURNING` 及 `FTS5 trigram` 中文全文检索）并采集 `EXPLAIN QUERY PLAN` 查询计划树。

## 复现步骤

首次初始化时，`scripts/seed.sh` 先检查容器内是否有 `sqlite3`。如果缺少该命令，脚本会运行 `apt-get update` 和 `apt-get install sqlite3`，需要容器能访问 Debian 软件源。离线使用时，请预先准备带有 CLI 的运行环境。

基础镜像使用固定摘要，APT 安装时未指定软件包版本。本批 [采集摘要](./output/summary.json) 记录的 SQLite 版本是 3.40.1。复现时请核对初始化输出的实际版本。

```bash
docker compose up -d
docker exec hello-docker-sqlite bash /workspace/scripts/seed.sh
docker exec hello-docker-sqlite bash /workspace/scripts/run.sh
node scripts/summarize.mjs
docker compose down -v
```
