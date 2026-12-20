# 单容器与进程基础 · 实验证据

**WSL Podman 历史实测已复核**。3 项业务断言通过，退出码为 0。本页引用 2026-10-04 的实际执行结果。

[🧪 实验台](/playground/?scenario=container-basics)可查看场景清单、锁定镜像和复现计划。

## 核对结果

容器输出约定标识后检查 /proc/self/status 的读取权限，并打印 Bash 版本。输出的三个字段分别对应进程启动、进程信息可读性和 Bash 5.2 版本断言。

~~~text
container=hello-docker
proc=readable
GNU bash, version 5.2.37(1)-release (x86_64-pc-linux-musl)
~~~

## 采集来源

- 采集时间 `2026-10-04T22:56:55.800Z`
- 运行平台 WSL · linux/amd64 · Podman 5.7.0
- 原始批次 `local-20261004-e8ece368`
- 全流程耗时 7.685 秒，包含准备、检查和清理
- 项目提交 `1532a7994c57a09ab80bf03efcb759e05e5ec26c`
- 工具提交 `1532a7994c57a09ab80bf03efcb759e05e5ec26c`
- 镜像引用 `docker.io/library/bash:5.2@sha256:3bee76a96d86d5d2d5efc7c1c570e5a7c95db22348a26944e0e546fa174e3324`，实际镜像 ID `sha256:63a6524ed18c3abb44b6241e3623bb111d0f49e46c9af2c6ec95ea121a5a7a2c`
- 复核记录 `evidence/container-basics/review.json`

## 证据范围

复核覆盖原始步骤、输入和输出摘要、镜像、断言及资源清理。该批次未单独记录 Rootless 和工作区修改状态，两项均保留为未知。复核时用当前源码重新比对摘要。后续如修改场景输入，请重新采集。
