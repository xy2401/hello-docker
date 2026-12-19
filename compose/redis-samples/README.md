# Redis 8.2 数据结构查询、原生 JSONPath、Lua 原子脚本与 SLOWLOG 剖析示例

本目录使用官方 `redis:8.2` 容器实测 8 类核心命令模式（`SCAN ... TYPE`、`ZRANGE ... BYSCORE REV`、`HMGET` 15 分钟分桶与紧凑 `listpack` 编码、`PFCOUNT` HyperLogLog 多键并集去重、`ZINTER WEIGHTS` 加权榜单、Redis 8.2 原生内置 `JSON.MGET` JSONPath 同元素过滤、`SET NX EX GET` 原子幂等锁以及 `EVAL` Lua 原子扣减配额追加 Stream），并采集 0 微秒阈值下的服务端 `SLOWLOG` 微秒耗时、`OBJECT ENCODING` 与 `MEMORY USAGE`。

## 复现步骤

```bash
docker compose up -d
docker exec -u root hello-docker-redis bash /workspace/scripts/seed.sh
docker exec -u root hello-docker-redis bash /workspace/scripts/run.sh
docker exec -u root hello-docker-redis chown -R "$(id -u):$(id -g)" /workspace/output
node scripts/summarize.mjs
docker compose down -v
```
