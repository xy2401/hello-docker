---
title: 🧪 实验台
aside: false
---

# 🧪 实验台

三个场景共用与 Actions 相同的清单和命令生成逻辑。下面的预期断言不会被当作已完成的验证；工作流首次成功后，证据面板才会显示实际结果。

<ReproductionAssistant />

## 使用路径

可以直接打开[单容器基础](/playground/?scenario=container-basics)、[多阶段构建](/playground/?scenario=image-build)或 [Compose 服务发现](/playground/?scenario=compose-http)。切换场景后复制页面地址，重新打开时会选中同一场景。项目绝对路径只用于当前页面的命令预览。

选择场景，阅读原始配置和镜像锁。在 Actions 中选择对应场景，成功后通过证据页面查看源码、工具版本与日志；本机 CLI 的 `plan` 可重新解析路径并生成命令文本。
