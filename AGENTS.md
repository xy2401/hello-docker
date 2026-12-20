# Repository Guidelines

## 改名、迁移和清理

- 不保留向后兼容。更换路径、名称、参数、接口或数据格式时，直接采用新约定，在同一次变更中更新所有受影响的调用方、文档、导航、配置、脚本和测试。
- 移除仅为旧版本保留的跳转页、旧锚点、别名、参数映射、双格式读写和回退分支。跨项目变更同步更新使用方，验证新入口和调用链，并检查是否仍有旧引用。
- 清理兼容代码时保护用户数据和原始采集证据。

## Project Structure & Module Organization

This project contains a Chinese VitePress handbook and shared Docker tooling. Pages live in `docs/`; theme components in `docs/.vitepress/theme/`; scenario manifests in `scenarios/`; experiment sources in `labs/`. Node ESM helpers live in `scripts/lib/`, the CLI in `bin/`, and focused tests in `tests/`. Actions evidence belongs in `evidence/`.

## Build, Test, and Development Commands

Use Node.js 22.16+. Run `npm ci`, then `npm run docs:dev` for port 24045. `npm run docs:build` regenerates the portable scenario catalog and builds documentation. `npm run check:manifests` checks scenarios and local links. `npm test` runs Node's test runner with fixture processes, without Docker.

Use `node bin/hello-docker.mjs plan --manifest scenarios/container-basics.json` for offline plans. GitHub Actions (Docker or Podman) and WSL (rootless Podman) are official capture environments. Record the source and engine separately. Keep common execution and evidence tools in hello-docker, product recipes and results in their product repositories. WSL runs use existing images only. Run `npm run test:capture` for focused collector checks. Execution, downloads, publication and remote Actions still require the corresponding authorization.

## Coding Style & Naming Conventions

Use two-space indentation, ESM imports, camelCase functions, PascalCase Vue components, and lowercase kebab-case routes/scenario IDs. Preserve Chinese explanations. Keep shared CSS and Chinese controls as local copies aligned with the shared design baseline. Builds use files within this repository; document commands from its own root.

## Testing Guidelines

Test argument escaping, pinned images, source/output hashing, failed assertions, deadlines, cleanup, and publication boundaries. Fixtures must never be published as verified evidence. Historical evidence remains tied to its captured source. No coverage threshold is configured.

## Commit & Pull Request Guidelines

Use descriptive `feat:`, `fix:`, `docs:`, or `chore:` subjects. Explain affected scenarios, validations, and limitations; include screenshots for interface changes. Scope bot commits to approved evidence directories and generated pages. Preserve unrelated work.

## Execution Permissions

Before remote publication, Actions dispatch, large downloads, isolated environments, full or multi-browser testing, or substantial additional workloads, explain scope, expected time/resources, and remote effects; obtain explicit permission. Notification or silence is not approval. Prefer existing environments and directly relevant lightweight checks.
