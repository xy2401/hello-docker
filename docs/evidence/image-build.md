# 锁定基础镜像与多阶段构建 · 实验证据

**WSL Podman 历史实测已复核**。2 项业务断言通过，退出码为 0。本页引用 2026-10-04 的实际执行结果。

[🧪 实验台](/playground/?scenario=image-build)可查看场景清单、锁定镜像和复现计划。

## 核对结果

构建阶段生成的文件可以在最终镜像中读取。只属于构建阶段的文件没有进入运行阶段。两个条件同时满足，才能判定阶段边界符合预期。

~~~text
artifact=hello-docker
build-only=absent
~~~

## 采集来源

- 采集时间 `2026-10-04T22:57:02.505Z`
- 运行平台 WSL · linux/amd64 · Podman 5.7.0
- 原始批次 `local-20261004-e8ece368`
- 全流程耗时 6.672 秒，包含准备、检查和清理
- 项目提交 `1532a7994c57a09ab80bf03efcb759e05e5ec26c`
- 工具提交 `1532a7994c57a09ab80bf03efcb759e05e5ec26c`
- 镜像引用 `docker.io/library/bash:5.2@sha256:3bee76a96d86d5d2d5efc7c1c570e5a7c95db22348a26944e0e546fa174e3324`，实际镜像 ID `sha256:63a6524ed18c3abb44b6241e3623bb111d0f49e46c9af2c6ec95ea121a5a7a2c`
- 构建产物镜像 ID `sha256:2aacc1120eb7ee2d3833fab587d04b651bd2a550b93f503f7c524f90e6feabe5`
- 复核记录 `evidence/image-build/review.json`

## 证据范围

复核覆盖原始步骤、输入和输出摘要、镜像、断言及资源清理。该批次未单独记录 Rootless 和工作区修改状态，两项均保留为未知。复核时用当前源码重新比对摘要。后续如修改场景输入，请重新采集。
