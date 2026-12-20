# 场景协议与证据

场景清单采用 JSON，`schemaVersion: 1`。它声明可复现输入和业务期望，执行结果由独立产物记录。

## 必要字段

| 字段 | 含义 |
| --- | --- |
| `id` / `title` | 稳定场景标识和中文标题 |
| `kind` | `container`、`build` 或 `compose` |
| `platform` / `timeoutMs` | 首批为 Linux amd64；总执行时限 |
| `images` | 直接 digest 引用，或 `.env.versions` 文件与键名 |
| `command` / `build` / `compose` | 对应类型的执行配置 |
| `mounts` | 首批只读源码挂载 |
| `assertions` | stdout/stderr 的 `includes` 或 `equals` 断言 |
| `output` | 指定证据目录与生成页面 |

查看真实示例可进入[🧪 实验台](/playground/)。命令使用 argv 数组，不通过主机 Shell 拼接执行。版本 1 有意限制挂载和 Compose 资源声明；扩展服务能力需要新增明确协议与测试。

## 成功条件

引擎连接、镜像平台与 digest 检查、构建或运行、业务断言和资源清理均成功，才能产生通过结果。执行后再次检查输入哈希，避免采集过程中源码变化。

退出码零不自动代表业务成功。替身进程结果带 `execution: fixture`，不能通过发布校验。

## 证据结构

`result.json` 保存源码和工具提交、工作区状态、时间、镜像、引擎、断言及文件摘要。`execution` 标明 GitHub Actions 或 WSL，`engine` 记录引擎名、版本与 Rootless 状态。只有云端采集带工作流 URL。标准输出、标准错误和步骤日志分别保存在 `stdout.txt`、`stderr.txt` 和 `steps.json`。

每次成功回写同时保留 `runs/<runId>-<resourceId>/` 的独立快照；目录根部保存最近一次结果。下载 Artifact 后可在相同源码字节上校验，runner 的绝对路径会转换为项目相对路径比较。

`check-evidence` 校验当前清单、源码、原始输出和断言。后续改动源码会使旧证据失去对当前输入的适用性，但不会重写其采集时间或来源。

## 旧证据如何处理

旧的 `.out.txt` 原样保留。已复核的 WSL 试点使用独立的 `review.json` 引用档案摘要，未记录的字段保留为空。页面优先校验新批次，不能通过核验的新批次会显示异常，不会以历史结果替代。
