# 分层镜像文件采集

公共工具接收已有镜像与产品配方。产品项目负责安装、版本锁、案例和原始批次。Docker 项目负责 Ubuntu 基线、Bash 全量扫描、JSON 整理与展示包核验。

## 执行环境与来源

正式采集支持 WSL 中的 rootless Podman，以及 GitHub Actions 上的 Podman 或 Docker。默认 `ENGINE=podman`。WSL 需要 Node.js 22、Podman 和 `podman-compose`。云端选择 Docker 时设置 `ENGINE=docker`。采集只读取已构建的本地镜像，缺镜像时会在扫描前停止。

`--source-root` 必须指向产品 Git 仓库根目录。配方可以位于仓库外的构建目录。工具会从产品和公共工具各自的 Git 检出读取提交和工作区状态。云端核对工作流所在仓库及提交，记录运行链接。WSL 实测不生成工作流链接。

## 单独构建基线

构建基线会更新系统并下载依赖。已有基线时跳过本节，直接运行下一节的采集命令。

```bash
export ENGINE=podman PODMAN_COMPOSE_PROVIDER=podman-compose
export BASE_IMAGE=localhost/hello-capture/ubuntu:26.04
bash support/capture/ubuntu/build.sh
```

Ubuntu 26.04 的来源 digest 写在 Compose 中；构建时更新系统，预装公共扫描工具，并把 apt 来源、包版本、归档 SHA-256 写进镜像的 `/usr/local/share/capture/`。更新后的镜像是可复用基线。后续构建读取实际镜像 ID；需要保持同一基线时直接复用该 ID，不重新执行系统更新。`gnu-coreutils` 提供 `gnustat` 等命令，避免 Ubuntu 默认 uutils 对非 UTF-8 路径和时间格式的差异。

SDKMAN/JDK 的 Dockerfile 位于 Lang；MongoDB 位于 SQL；Erlang/RabbitMQ 位于 MQ。各站明确传入本工具目录或固定提交 checkout，不假定兄弟目录存在。产品 Compose 按父镜像、子镜像顺序显式构建，不能用 `depends_on` 表示构建依赖。

## 采集入口

每个扫描或案例容器最长运行 20 分钟，单条命令由记录器另行限时。失败或中断时只尝试清理本批次独有名称的容器，诊断写入 `results/cleanup.log`。不会删除已有镜像或其他项目的容器。

产品完成镜像构建后，按配方中 `stages` 的顺序和 ID 传入对应镜像。每个阶段需要唯一的 `id` 和展示名称 `label`。以下示例使用 Java 配方，环境变量由调用方设置。

```bash
bash scripts/capture/run.sh \
  --source-root "$PRODUCT_ROOT" \
  --recipe "$RECIPE_PATH" \
  --workspace "$NEW_CAPTURE_DIRECTORY" \
  --stage "ubuntu=$BASE_IMAGE_ID" \
  --stage "sdkman=$SDKMAN_IMAGE_ID" \
  --stage "jdk=$JDK_IMAGE_ID" \
  --site "$LOCAL_SITE_BUNDLE_DIRECTORY"
```

MongoDB 的阶段为 `ubuntu → mongodb`，RabbitMQ 的阶段为 `ubuntu → erlang → rabbitmq`。这两种产品的构建工具都会生成带有引擎、配方摘要和镜像 ID 的 `images.json`，直接传给公共入口即可。两种镜像参数 `--images`、`--stage` 只能选择一种。

```bash
bash scripts/capture/run.sh \
  --source-root "$PRODUCT_ROOT" \
  --recipe "$RECIPE_PATH" \
  --images "$BUILD_OUTPUT_DIR/images.json" \
  --workspace "$NEW_CAPTURE_DIRECTORY"
```

若只需核对配方与构建记录，可运行 `node scripts/capture/bundle.mjs build-stages "$RECIPE_PATH" "$BUILD_OUTPUT_DIR/images.json" "$ENGINE"`。它只读文件，输出各层的镜像 ID。配方字节、引擎、阶段顺序及镜像标识必须匹配。执行采集前还要检查本地镜像、linux/amd64 平台及父层链，全程使用实际镜像 ID。每次使用全新的 workspace，旧批次不可覆盖。

只有一个读写绑定挂载：`workspace:/capture`。其中 `scripts/` 是本批脚本副本，`results/` 保存原始记录，`work/` 存案例临时文件。建议 workspace 放在 WSL 的 Linux 文件系统，源代码仍可位于 Windows 工作区。采集容器禁用外网；服务案例在单独的新容器里运行并使用回环连接。

扫描使用 `find -P`、GNU `stat`/`sha256sum`、`getfacl`、`getfattr`、`getcap` 和 `lsattr`。NUL 分隔保留含换行或非 UTF-8 的路径；普通文件计算哈希，设备/FIFO/socket 只记录元数据。原始 mode、权限、属主、大小、块数、时间、链接、设备、ACL/xattr/capabilities、包归属均保留。CLI 无法提供的 statx mask 等字段明确标记 unsupported。采集不归档目标文件内容；只复制指定目录中安装来源、哈希与版本等小型证据文件。

虚拟挂载、`/capture` 和容器运行时生成的身份/网络文件明确列入排除项。遍历、读取、哈希失败或扫描期间发生变化，批次不能通过。inode、atime、ctime 和目录分配大小不参与产品归属；相邻镜像差异及基线到最终镜像的总差异分别保存。产品命令只从配方声明的安装根目录和命令目录生成，SDKMAN 缓存、系统命令和包装脚本不自动算成产品。

## 记录与导入

每一步案例保留 argv、cwd、输入、stdout、stderr、退出码和断言；失败或缺失的执行结果不会替换成示例文本。配方仅支持明确的 `equals/includes/matches` 断言。

```bash
node scripts/capture/bundle.mjs verify "$CAPTURE_DIRECTORY"
node scripts/capture/bundle.mjs archive "$CAPTURE_DIRECTORY" "$NEW_PRODUCT_ARCHIVE"
node scripts/capture/bundle.mjs import "$CAPTURE_DIRECTORY" "$LOCAL_SITE_BUNDLE_DIRECTORY"
```

archive 只复制清单、元数据、脚本与执行证据，不复制 `work/` 内的数据库或其他案例文件。原始引擎信息留在归档的 `results/engine.json` 中，包含主机信息，归档应限制访问。公开展示包使用精简字段，`execution` 记录 `local-wsl` 或 `github-actions`，`engine` 只记录名称、版本和 rootless 状态。协议版本 2、批次 ID、镜像链、工具提交、产品提交、工作区修改标记、实际源文件哈希和分块哈希一并保留。

导入时先核验批次与原始证据，只有通过的真实批次才能更新 `versions.json` 并切换 `import-lock.json`。部分完成和失败批次保留诊断，不改写站点版本。清单位于 `runs/<采集 ID>/manifest.json`，两个入口文件的当前批次必须一致。页面读取本站数据，每目录按 500 项分块、每页 50 项。原始 JSONL 属于产品项目的归档。

手动 Actions 可调用相同脚本，只上传产物。工具不自动提交、推送或发布镜像。新基线更新会产生新 image ID 与新批次；旧证据不会被改写。

## 聚焦验证

```bash
npm run test:capture
```

Linux 扫描器测试覆盖隐藏/非可执行/空文件、非 UTF-8 名称、链接、特殊权限、稀疏文件、ACL/xattr 解析、元数据变化和实际权限拒绝。完整网站构建不是采集入口的前置步骤。
