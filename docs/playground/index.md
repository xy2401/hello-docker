---
title: 🧪 实验台
aside: false
---

# 🧪 实验台

三个场景共用同一份清单。下方命令为 Docker 计划预览，预期断言只说明验收条件。通过校验的记录会标明采集来源与容器引擎。

<ReproductionAssistant />

## 使用路径

可以直接打开[单容器基础](/playground/?scenario=container-basics)、[多阶段构建](/playground/?scenario=image-build)或 [Compose 服务发现](/playground/?scenario=compose-http)。切换场景后复制页面地址，重新打开时会选中同一场景。项目绝对路径只用于当前页面的命令预览。

选择场景，阅读原始配置和镜像锁。可在 GitHub Actions 中运行，也可在 WSL 用 `plan --engine podman` 核对缓存镜像和命令后再采集。具体要求见[公共工具](../support/)。
