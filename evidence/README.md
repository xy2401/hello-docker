# 场景验证产物

`review.json` 是 2026 年 10 月 WSL Podman 试点的脱敏复核记录，关联实际源码、工具提交和原始日志摘要。复核使用 `scripts/lib/review-podman.mjs`，不执行归档中的脚本。可通过 `PODMAN_REVIEW_ARCHIVE` 指定 `reports/podman-local-2026-10-05`，并用 `LANG_REVIEW_ROOT` 指定 hello-lang 仓库，再运行 `node --test tests/review-podman.test.mjs` 只读复验。

每个场景成功后保存 `result.json`、`stdout.txt`、`stderr.txt` 和 `steps.json`。页面输出位于 `docs/evidence/`。

替身进程测试数据不进入此目录。历史产物对应其 source SHA、tool SHA、镜像 digest 和工作流 URL，源码变化后需要重新验证。
