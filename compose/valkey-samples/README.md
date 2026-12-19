# Valkey 9.0 字段级 Hash TTL (HEXPIRE)、Stream 消费组与 COMMANDLOG 剖析示例

本目录使用官方 `valkey/valkey:9.0` 容器实测 8 类核心命令模式（`SCAN ... TYPE`、`ZRANGE ... BYSCORE REV`、Valkey 9.0 原生 Hash 字段级过期 `HEXPIRE` + `HTTL` 三态返回、紧凑 `listpack` Hash 15 分钟分桶、`PFCOUNT` 跨地域 HyperLogLog 并集、`ZINTER WEIGHTS` 加权榜单、`SET NX EX GET` 原子幂等锁以及 `XREADGROUP` + `XPENDING` 消费组巡检），并采集 0 微秒阈值下的 `COMMANDLOG GET ... SLOW`、`OBJECT ENCODING` 与 `MEMORY USAGE`。

## 复现步骤

```bash
docker compose up -d
docker exec -u root hello-docker-valkey bash /workspace/scripts/seed.sh
docker exec -u root hello-docker-valkey bash /workspace/scripts/run.sh
docker exec -u root hello-docker-valkey chown -R "$(id -u):$(id -g)" /workspace/output
node scripts/summarize.mjs
docker compose down -v
```
