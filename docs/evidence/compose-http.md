# Compose 服务发现与健康检查 · 实验证据

**WSL Podman 历史实测已复核**。2 项业务断言通过，退出码为 0。本页引用 2026-10-04 的实际执行结果。

[🧪 实验台](/playground/?scenario=compose-http)可查看场景清单、锁定镜像和复现计划。

## 核对结果

客户端通过服务名访问 HTTP 服务。状态码 200 和响应正文 hello-docker 均符合清单要求。下方仅展示客户端业务输出，完整日志的摘要另存于复核记录。

~~~text
http=200
payload=hello-docker
~~~

## 停止服务时的警告

服务在 10 秒内没有自行退出，podman-compose 随后强制停止了容器。客户端与清理步骤均以 0 退出，前后清单确认本次运行没有遗留资源。该记录不能证明服务已优雅退出。

~~~text
WARNING:podman_compose:container did not shut down after 10 seconds, killing
~~~

## 采集来源

- 采集时间 `2026-10-04T22:57:45.652Z`
- 运行平台 WSL · linux/amd64 · Podman 5.7.0 · podman-compose 1.5.0
- 原始批次 `local-20261004-e8ece368`
- 全流程耗时 43.112 秒，包含准备、检查和清理
- 项目提交 `1532a7994c57a09ab80bf03efcb759e05e5ec26c`
- 工具提交 `1532a7994c57a09ab80bf03efcb759e05e5ec26c`
- 镜像引用 `docker.io/library/python:3.12-slim@sha256:2c941e860699f878900b0edc2403613c234d4b32eda3cc9fa7036991a2a63c4a`，实际镜像 ID `sha256:613c5454f914638dc2bfcab71c8630de0089f7ebff0a7239b54f34866c4b6051`
- 复核记录 `evidence/compose-http/review.json`

## 证据范围

复核覆盖原始步骤、输入和输出摘要、镜像、断言及资源清理。该批次未单独记录 Rootless 和工作区修改状态，两项均保留为未知。复核时用当前源码重新比对摘要。后续如修改场景输入，请重新采集。
