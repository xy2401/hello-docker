# Actions 执行与自动回写

容器实验使用手动 `workflow_dispatch`。普通代码推送不启动新容器采集。当前工作流使用 `ubuntu-24.04` 和 Node.js 22。

## 选择引擎和镜像来源

Docker 的 `verify-docker.yml` 和 Shell、Lang 的 `collect-docker-pilot.yml` 共用两个输入。

| 输入 | 默认值 | 作用 |
| --- | --- | --- |
| `engine` | `docker` | 可选择 `podman`，采集记录分别保存执行平台、引擎名称、版本和 Rootless 状态。 |
| `pull` | `false` | 仅使用 runner 缓存。缺镜像时停止。获得下载授权后，手动勾选才会拉取清单锁定的镜像。 |

新建的云端 runner 可能没有所需镜像。执行前先核对镜像摘要和下载范围。公共动作会检查所选引擎能否使用，选择 Compose 场景时还会检查对应的 Compose 工具。Podman 需要 PATH 中已有 `podman-compose`，且 `python3` 可以导入 `yaml`。缺少能力时会在拉取镜像前提示原因，不自动安装工具或切换引擎。

这两个输入只控制场景采集。WSL 的正式采集使用 Rootless Podman，始终只读本地镜像缓存。分层镜像构建使用独立工作流。

## 工作流路径

1. 检出本次工作流源码，校验场景清单。
2. 检查所选引擎及镜像策略，按摘要核对实际镜像身份，按需执行已授权的拉取。
3. 执行场景，检查退出码、业务输出和清理结果。
4. 无论成功或失败，尽量保存 14 天 Artifact。
5. 成功后重新检出源码，校验 Artifact，生成页面并构建相关文档。
6. 检查目标分支仍指向采集时的 SHA，提交指定证据和页面。

`all` 最多同时执行两个本项目场景，任何场景失败都会停止整批发布。失败日志不会被当作成功结果回写。

## 跨项目复用

Shell 和 Lang 的调用工作流要求输入已发布 hello-docker 的完整 **40 位 SHA**，先检出该版本，再调用公共 composite action。执行任务使用读取权限，发布任务通过所属仓库的 `GITHUB_TOKEN` 写回自身；不向其他仓库推送。

```yaml
with:
  manifest: support/docker/bash-env.json
  output: .artifacts/bash-env
  tool-sha: 已发布的完整提交SHA
  engine: podman
  pull: 'false'
```

这里只展示输入关系，完整可用工作流在各项目的 `collect-docker-pilot.yml`。

## 回写与竞争

发布脚本只暂存清单允许的证据目录和页面。若远程分支已前移，保留 Artifact 并要求重新采集；不会强制推送或把过期证据 rebase 到新源码上。

仓库回写不等于线上部署完成。站点继续使用自身托管方式；使用 `GITHUB_TOKEN` 的普通推送通常不会触发另一个 Actions 工作流，因此不能假定 bot 提交会自动运行文档部署任务。

## 当前状态与资料

现有的[三个场景记录](/evidence/)来自 WSL Podman 历史批次复核。云端新执行会单独记录工作流 URL。远程发布、执行与镜像下载范围需在实际操作前确认。

参考 [composite action](https://docs.github.com/en/actions/tutorials/create-actions/create-a-composite-action)、[Artifact](https://docs.github.com/en/actions/tutorials/store-and-share-data)与[工作流触发规则](https://docs.github.com/en/actions/how-tos/write-workflows/choose-when-workflows-run/trigger-a-workflow)。
