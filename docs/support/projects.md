# 五个项目的接入路线

公共支持首先整合执行机制，各项目的业务语义、版本目录和教程归属保持明确。

## 首批两项试点

| 项目 | 场景 | 本地入口 | 新证据位置 |
| --- | --- | --- | --- |
| hello-shell | Bash 环境信息 | `docker:plan` / `docker:check` | `demos/bash/docker-pilot/` |
| hello-lang | Python 基础程序 | `docker:plan` / `docker:check` | `demos/python/docker-pilot/` |

Bash 使用原有 5.2 镜像锁；Python 使用原有 3.12 镜像锁，不与浏览器 Python 3.14 混为一谈。各自原采集命令与历史证据保留。

独立克隆时，可把工具仓库放在相邻目录，或设置 `HELLO_DOCKER_HOME`。先离线验证计划。实际执行可选择 WSL 的 Rootless Podman，或在 GitHub Actions 使用 Docker 或 Podman。

## 软件采集与运行环境

Java、MongoDB、RabbitMQ 的[分层采集](./software-capture)共用 Ubuntu 基线。各产品项目维护配方、安装脚本、案例和原始批次。

- **hello-lang** 按 SDKMAN 和 JDK 两层构建 Java 运行环境。
- **hello-sql** 在 Ubuntu 基线上安装 MongoDB 及配套工具。另有 [21 套数据库 Compose 实例](/docker/compose-samples)提供查询结果与执行计划。浏览器存储分为 IndexedDB 与 `*-WASM` 两个独立手册，均由 Hello SQL 维护。
- **hello-mq** 依次构建 Erlang 和 RabbitMQ 镜像，维护消息拓扑、生产消费、重试、幂等和 Broker 状态断言。
- **hello-wasm** 维护 RISC-V 工具链、转换、运行时分片及浏览器验证。

## 接入前检查

明确输入版本、状态生命周期、成功条件、输出目录和清理范围。先选小场景试点，不把单容器验证扩写为整个产品已通过。

公共协议遇到无法表达的业务需求时，记录缺口并扩展协议与测试；不要把领域断言退化成“退出码零”或“文件存在”。
