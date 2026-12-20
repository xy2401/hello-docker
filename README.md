# Hello Docker

容器基础、Docker / Podman / Kubernetes 生态手册、快速启动 Docker / Podman Compose 服务合集，以及 Hello 项目共用的 Docker 场景脚本与 GitHub Actions 验证支持。

## 本地开发

使用 Node.js 22.16+：

```powershell
npm ci
npm run docs:dev
npm run check
npm run docs:build
```

文档地址为 `http://127.0.0.1:24045/`。`DOCS_BASE` 支持子路径部署。

## Cloudflare Workers 部署

仓库根目录的 [wrangler.jsonc](wrangler.jsonc) 声明了构建命令和静态资源目录。Wrangler 在部署阶段执行 `npm run docs:build`，随后发布 `docs/.vitepress/dist`；页面使用静态 HTML 路由和 VitePress 的 404 页面。

在 Cloudflare Workers 中导入本仓库，Worker 名称使用 `hello-docker`（与配置中的 `name` 一致），根目录使用仓库根目录，**构建命令留空**，部署命令保留默认的 `npx wrangler deploy`。构建环境使用 Node.js 22.16+，站点默认部署到域名根路径 `/`，无需设置 `DOCS_BASE`。

构建命令由 Wrangler 执行，不依赖控制台自动填充构建命令字段。配置方式见 [Wrangler 自定义构建](https://developers.cloudflare.com/workers/wrangler/custom-builds/)和 [Workers 静态站点路由](https://developers.cloudflare.com/workers/static-assets/routing/static-site-generation/)。

## Compose 服务合集

服务目录遵循 [案例目录约定](compose/README.md)，以 `meta.json` 统一声明输入、输出和运行入口。[Compose 实例目录](docs/docker/compose-samples.md)列出 21 套数据库示例。以 [MongoDB 官方样例导入](compose/mongo-samples/README.md)为例，从 hello-docker 根目录执行以下命令。

```bash
cd compose/mongo-samples
docker compose up -d
docker exec -u root hello-docker-mongo bash /workspace/scripts/import-samples.sh
docker exec hello-docker-mongo bash /workspace/scripts/run.sh
docker compose down
```

Compose 将当前服务目录共享到容器的 `/workspace`；`scripts/` 中的 Bash 脚本按需下载 MongoDB 官方 Atlas Sample Datasets 归档、导入全部样例库并查询验证。下载文件保留在宿主机的 `data/`，该目录已被 Git 忽略；MongoDB 运行时的数据文件使用独立命名卷。Podman 使用相同文件，将命令中的 `docker` 替换为 `podman`。

[MFlix 业务语句](compose/mongo-samples/README.md#mflix-业务输入与生成结果) 将官方应用的数据库调用整理为纯粹的 `input/*.js` 表达式，由统一脚本通过 mongosh 执行增删改查、索引和聚合，直接结果生成到同名 `output/*.js.json`。普通写入使用临时练习库；来源、验证及额外搜索条件单独记录在汇总中。

## 离线工具

[向量数据与检索验证](docs/support/vectors.md) 说明如何用现有 MongoDB 官方归档准备 `movies.f32`，核对四个查询的精确前五名，并将只读输入交给语言程序与数据库。原始归档与向量文件保留在本地缓存，仓库只保存小型参考和采集记录。

```powershell
node bin/hello-docker.mjs check-manifest --manifest scenarios/container-basics.json
node bin/hello-docker.mjs plan --manifest scenarios/container-basics.json --shell powershell
node bin/hello-docker.mjs plan --manifest scenarios/compose-http.json --json
```

这些命令只读取配置与源码。场景可以在 GitHub Actions 或 WSL 的 Rootless Podman 中采集。执行位置与引擎分别记录，测试替身不能导入正式证据。WSL 在发行版内使用 Node.js，要求本地已有清单锁定的镜像。缺少镜像时停止，不自动拉取。

以下命令以单容器实验为例。先检查计划，获得执行许可后再运行后续步骤。每次使用新的输出目录。`import-evidence` 在本地复核并写入证据和页面，不提交或推送。`publish-evidence` 只交给授权的 Actions 发布任务。

```bash
manifest=scenarios/container-basics.json
dir=.artifacts/container-basics-001
node bin/hello-docker.mjs plan --engine podman --manifest "$manifest"
node bin/hello-docker.mjs run --engine podman --manifest "$manifest" --output "$dir"
node bin/hello-docker.mjs check-evidence --manifest "$manifest" --evidence "$dir"
node bin/hello-docker.mjs import-evidence --manifest "$manifest" --evidence "$dir"
```

Podman 的 Compose 场景需要已有的 `podman-compose` 和可供 `python3` 导入的 PyYAML。WSL 不允许 `--pull`。

## 手动 Actions 验证

`verify-docker.yml` 可选择 `container-basics`、`image-build`、`compose-http` 或 `all`，使用 Linux amd64、锁定的镜像 digest，并保存 14 天 Artifact。成功后单独的发布任务验证结果、检查目标分支是否前移，提交指定证据目录和页面到本仓库。任何场景失败都保留日志并停止该批发布。

三个项目的[手动场景工作流](docs/support/actions.md)都可用 `engine` 选择 Docker（默认）或 Podman。组合动作先检查引擎和所需的 Compose 能力，不安装缺失的容器工具。`pull` 默认关闭，缺少缓存镜像时该次采集会停止。仅在已获授权时勾选 `pull`，允许云端按清单摘要拉取镜像。

三个场景的[历史证据](docs/evidence/index.md)来自 WSL Podman 试点。新执行成功后可导入独立批次，复核记录保留在各场景的 `review.json` 中。

## 为其他项目提供支持

- 公共组合动作 `action.yml` 接收 `manifest`、`project-root`、`output`、`tool-sha`、`engine` 和 `pull`。
- `templates/`：调用工作流与离线 CLI 入口模板。
- Shell Bash、Lang Python 已接入独立试点场景；各项目保留自己的业务断言和原采集入口。
- 调用工作流要求输入已发布的 **40 位 hello-docker 提交 SHA**，检出该版本后调用 action；不使用浮动 `main`。
- 公开工具仓库可通过调用仓库的 `GITHUB_TOKEN` 读取。此模板显式检出工具源码；私有工具仓库需要具备该仓库读取权限的检出凭据，单独配置 action 共享访问不能代替 checkout 权限。不要把令牌写进源码。

[项目接入路线](docs/support/projects.md)说明各项目当前的运行入口与维护范围。Podman 与 Kubernetes 实验文件独立于场景执行矩阵。

## 软件命令与完整文件采集

Hello Docker 提供 [Ubuntu 26.04 基线](support/capture/ubuntu/Dockerfile)和[分层采集脚本](scripts/capture/README.md)。各产品仓库维护自己的配方、版本锁、案例、原始批次和展示包。

| 产品 | 采集入口 | 镜像顺序 |
| --- | --- | --- |
| Java | [hello-lang](https://github.com/xy2401/hello-lang/tree/main/support/capture/java) | Ubuntu → SDKMAN → JDK |
| MongoDB | [hello-sql](https://github.com/xy2401/hello-sql/tree/main/support/capture/mongodb) | Ubuntu → MongoDB |
| RabbitMQ | [hello-mq](https://github.com/xy2401/hello-mq/tree/main/support/capture/rabbitmq) | Ubuntu → Erlang → RabbitMQ |

用 `npm run test:capture` 检查采集脚本与展示包处理。正式采集支持 WSL 的 Rootless Podman 与 GitHub Actions 的 Docker 或 Podman。核验、归档与导入命令见[软件命令与完整文件采集](docs/support/software-capture.md)。

## 目录

`docs/` 包含手册和实验台，`compose/` 收录本地服务与配套脚本。`scenarios/` 定义场景清单，`labs/` 保存实验源码，`scripts/lib/` 提供公共逻辑，`tests/` 保存测试。`evidence/` 保存已核验的场景记录，`.github/workflows/` 定义工作流。

实验台通过 `/playground/?scenario=<场景 ID>` 打开对应的复现计划。选项来自场景清单，手动切换后可复制地址分享。项目路径与命令内容留在本页。

公共视觉模板的副本保存在 `docs/.vitepress/`，构建使用本仓库内的文件。运行时转换与 WASM 资产由独立的 [hello-wasm 仓库](https://github.com/xy2401/hello-wasm)维护。
