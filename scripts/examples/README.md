# 教学示例采集

语言与 Shell 站点分别在自己的 `scripts/example-config.js` 中登记示例、版本命令、参数、输入文件和断言。公共工具只处理选中的案例，独立于软件分层采集和业务场景验证。计划阶段不接触容器引擎。

## 选择一个示例

从产品仓库执行，指定 `HELLO_DOCKER_HOME` 指向本仓库，默认路径为同级 `../hello-docker`。以下命令均只生成计划。

```bash
# hello-lang
npm run collect:examples -- --example demos/java/jdk11/env --plan
npm run collect:examples -- --lang java --version 21 --plan
# hello-shell
npm run collect:examples -- --example demos/bash/06_pipes_files.sh --plan
npm run collect:tools -- --lang bash --plan
```

- 选择器必须包含 `--example` 或 `--lang`。两者及 `--version` 同时指定时取交集。一个命令覆盖多种镜像时，逐一按产品的 `.env.versions` 查找对应锁。
- 已有镜像可传 `--image` 覆盖一组案例，参数为带 `sha256:` 前缀的完整镜像 ID 或仓库名加 `@sha256:` 摘要。每次执行前先检查本地镜像，拒绝可变标签。单个镜像覆盖不能跨版本组。
- 移除 `--plan` 才会尝试运行。仅接受 WSL 的 rootless Podman 和 Linux GitHub Actions 的 Docker 或 Podman。所有教学命令均禁用联网和镜像拉取。云端手动工作流仅在明确勾选 `prepare` 后单独预取所选摘要。
- 传入容器的是登记的 UTF-8 源文件和必需的输入文件，按 LF 规范化后只读挂载。探针仅运行版本命令，无源码挂载。脚本保留标准输出与标准错误，并把非零退出、断言失败、超时或输出过大视为整批失败。

## 核对记录

采集完成后每个选中项写入 `demos/.../<文件名>.example.json`。每条记录包含来源仓库、产品与工具提交和工作区状态、执行平台、引擎版本及 rootless 状态、工作流地址、实际镜像 ID、命令参数、输入摘要、版本与程序的退出码、耗时、输出及断言。完整性摘要用于发现文件变化，不能替代对来源仓库和工作流的审查。旧文本保留为原始资料。

`collect:tools` 单独执行工具清单和产品核对。它读取已通过校验的示例记录，核对当前镜像 ID，拒绝用历史文本填补缺失项。多镜像产品按 `--plan` 列出的顺序重复给出 `--image`。HTML/CSS 保留校验与本地 HTTP 取回测试。工具清单不反向覆盖示例。

站点内 `scripts/shared-capture/examples/record.mjs` 和 `scripts/shared-capture/capture/provenance.mjs` 是离线校验副本，维护源分别位于本目录和 `../capture`。站点日常阅读和构建均不需要检出工具仓库。定向测试使用 `node --test tests/examples.test.mjs`，测试替身只写临时目录。
