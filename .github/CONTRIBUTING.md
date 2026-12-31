# Contributing to PodPilot (HarmonyOS) / 贡献指南

[English](#english) · [简体中文](#简体中文)

---

## English

Thanks for contributing to **PodPilot** (`warecast/next-orca-harmony`), an independent open-source multi-protocol HarmonyOS client (Remote Terminal & Agent Manager) supporting Orca, Herdr, tmux, Rex, and extensible backends. Issues and pull requests in **English or Chinese** are both warmly welcome — maintainers mirror your language in replies.

Please follow our [Code of Conduct](./CODE_OF_CONDUCT.md). Found a security vulnerability? Do **not** open a public issue or PR; report it privately as described in [`SECURITY.md`](./SECURITY.md).

### Scope & Upstream Boundary

- **Active surfaces in this repository**: `harmony/` (ArkTS/ArkUI multi-protocol client including `backends/core`, `orca`, `herdr`, `tmux`, `rex`, `harmony/mobile-adapter/`, `harmony/tailscale-go/` shared SSH/`tsnet` bridge, `harmony/i18n/`, `harmony/scripts/`) and `cloud/apps/push/` (HMS push gateway).
- **Upstream baseline**: `src/`, `mobile/`, `docs/` (outside `harmony/`), and root `package.json` track [`stablyai/orca`](https://github.com/stablyai/orca). Please file Orca desktop app or Orca core protocol bugs/requests upstream at [`stablyai/orca`](https://github.com/stablyai/orca/issues/new/choose).

### Local Setup

- Node.js 24 and the `pnpm` version specified by `packageManager` in [`package.json`](../package.json)
- DevEco Studio and HarmonyOS SDK (`API 20+` / HarmonyOS `6.0+`)
- Optional: Go 1.27+ and the DevEco OHOS NDK only if rebuilding `harmony/tailscale-go/` (`liborca_tsnet.so`)

```bash
pnpm install
pnpm harmony:doctor
pnpm harmony:dev -- --build-only
pnpm harmony:dev
```

### Branch Naming

Use clear, descriptive branch names such as `feat/terminal-key-layout`, `fix/composer-effort-bar`, `docs/update-contributing`, or `chore/cleanup-templates`. Avoid vague names like `test`, `misc`, or `changes`.

### Code & UI Guidelines

- Keep changes scoped to `harmony/` or `cloud/apps/push/` unless an upstream baseline change is explicitly required.
- Avoid unnecessary edits to upstream baseline files (`src/`, `mobile/`, root `package.json`, and `docs/`).
- Support all HarmonyOS form factors and modes: Phone portrait, Tablet landscape split view, floating window / split-screen resizing, and light/dark mode.
- Keep `harmony/i18n/locales/zh/` and `harmony/i18n/locales/en/` in sync and regenerate generated files with `node harmony/i18n/generate-i18n.mjs`.
- Never commit signing materials, private credentials, tokens, pairing codes, unredacted logs, personal emails, or machine-local paths.
- Reuse existing modules before adding parallel logic, and name files after their concrete domain concept rather than generic names like `helpers`, `utils`, `common`, or `misc`.

### Checks Before Opening a PR

```bash
pnpm check:changed
pnpm harmony:regression
pnpm harmony:check-boundary
node harmony/i18n/generate-i18n.mjs --check   # if UI copy or locales changed
pnpm harmony:dev -- --build-only
```

Regression scripts in `harmony/scripts/` cover costly silent regressions: protocol/codecs, parsers, security/ArkWeb sandbox boundaries, layout budget invariants, and concurrency/state invariants. For UI or interaction changes, verify directly on device or emulator.

### Pull Request & Review Etiquette

- Fill in [`.github/pull_request_template.md`](./pull_request_template.md), explain what changed and why, link any related issue, and include redacted before/after screenshots or recordings for UI changes. Keep each PR focused on one topic.
- Reviews aim to be friendly, specific, and actionable, distinguishing blocking issues (`issue:` / `blocking:`) from optional suggestions (`suggestion:` / `nit:`).
- If a PR develops merge conflicts or needs a small follow-up fix before a release, maintainers are happy to help rebase or patch it while preserving your `Co-authored-by` credit.
- Every merged contributor PR receives a concrete thank-you comment noting what shipped and in which release/channel.
- Maintainers mirror your language (Chinese or English) in issue/PR threads; major announcements may be posted bilingually.
- Version bumps (`harmony/AppScope/app.json5`), tags, and releases are maintainer-managed. Do not include release version changes unless asked. User-facing release note entries in `harmony/CHANGELOG.md` follow [`harmony/RELEASE_NOTES_TEMPLATE.md`](../harmony/RELEASE_NOTES_TEMPLATE.md).

### Getting Help

Open an [issue](https://github.com/warecast/next-orca-harmony/issues/new/choose) for PodPilot HarmonyOS bugs, feature requests, or usage questions. For upstream Orca desktop/core questions, use [`stablyai/orca`](https://github.com/stablyai/orca/issues/new/choose).

---

## 简体中文

感谢为 **PodPilot**（`warecast/next-orca-harmony`）做贡献！这是一个支持 Orca、Herdr、tmux、Rex 及可扩展后端的独立开源多协议鸿蒙客户端（远程终端与智能体管理）。无论**中文或英文**的 Issue 与 PR 都非常欢迎，维护者会默认使用与你相同的语言回复。

参与协作请遵守我们的[行为准则](./CODE_OF_CONDUCT.md)。如发现安全漏洞，**请勿**公开提交 Issue 或 PR，请按 [`SECURITY.md`](./SECURITY.md) 指引通过私密渠道上报。

### 维护范围与上游边界

- **本仓活跃目录**：`harmony/`（ArkTS/ArkUI 多协议客户端，含 `backends/core`、`orca`、`herdr`、`tmux`、`rex`、`harmony/mobile-adapter/`、`harmony/tailscale-go/` 共享 SSH/`tsnet` 桥接、`harmony/i18n/`、`harmony/scripts/`）以及 `cloud/apps/push/`（HMS 推送网关）。
- **上游基线**：`src/`、`mobile/`、`docs/`（`harmony/` 之外）与根目录 `package.json` 跟踪 [`stablyai/orca`](https://github.com/stablyai/orca)。Orca 桌面端或核心协议问题请直接提交至上游 [`stablyai/orca`](https://github.com/stablyai/orca/issues/new/choose)。

### 本地环境准备

- Node.js 24 以及 [`package.json`](../package.json) 中 `packageManager` 指定的 `pnpm` 版本
- DevEco Studio 与 HarmonyOS SDK（`API 20+` / HarmonyOS `6.0+`）
- 可选：仅在重新编译 `harmony/tailscale-go/`（`liborca_tsnet.so`）时需要 Go 1.27+ 与 DevEco OHOS NDK

```bash
pnpm install
pnpm harmony:doctor
pnpm harmony:dev -- --build-only
pnpm harmony:dev
```

### 分支命名

请使用清晰语义化的分支名，如 `feat/terminal-key-layout`、`fix/composer-effort-bar`、`docs/update-contributing`、`chore/cleanup-templates`，避免 `test`、`misc`、`changes` 等模糊名称。

### 代码与界面规范

- 除非明确需要上游基线同步，改动请聚焦于 `harmony/` 或 `cloud/apps/push/`。
- 避免无关改动上游基线文件（`src/`、`mobile/`、根 `package.json` 与 `docs/`）。
- 兼顾多形态与深浅色：手机竖屏、平板横屏分栏、悬浮窗 / 分屏缩放，以及浅色与深色模式。
- 修改界面文案时同步维护 `harmony/i18n/locales/zh/` 与 `harmony/i18n/locales/en/`，并运行 `node harmony/i18n/generate-i18n.mjs` 重新生成。
- 严禁提交签名材料、私钥凭据、令牌、配对码、未脱敏日志、个人邮箱或本机路径。
- 优先复用现有模块；文件按具体领域概念命名，避免 `helpers`、`utils`、`common`、`misc` 等泛化命名。

### 提交 PR 前的自检命令

```bash
pnpm check:changed
pnpm harmony:regression
pnpm harmony:check-boundary
node harmony/i18n/generate-i18n.mjs --check   # 若修改了界面文案或语言包
pnpm harmony:dev -- --build-only
```

`harmony/scripts/` 中的回归脚本聚焦高成本静默回归：协议/编解码、解析器、安全与 ArkWeb 沙箱边界、布局预算不变量以及并发/状态不变量。UI 或交互改动请在真机或模拟器验证。

### PR 与评审协作礼仪

- 请按 [`.github/pull_request_template.md`](./pull_request_template.md) 填写改动说明、关联 Issue、测试环境，UI 改动附上已脱敏的前后对比截图或录屏；每个 PR 尽量只聚焦一个主题。
- 评审保持友好、具体、可执行，明确区分阻塞项（`issue:` / `blocking:`）与可选建议（`suggestion:` / `nit:`）。
- 若 PR 出现合并冲突或发版前需小幅调整，维护者可以协助 rebase 或补齐微调，并在提交信息中保留原作者的 `Co-authored-by` 署名。
- 每个合并的外部贡献者 PR 都会收到具体的致谢留言，说明合并内容及对应发布版本/渠道。
- Issue / PR 互动回复默认使用与你相同的语言；重要发布公告或跨语种线程会采用中英双语。
- 版本号递增（`harmony/AppScope/app.json5`）、tag 与发版由维护者统一管理，如无要求请勿附带版本号变更；用户可见变更说明遵循 [`harmony/RELEASE_NOTES_TEMPLATE.md`](../harmony/RELEASE_NOTES_TEMPLATE.md)。

### 获取帮助

PodPilot 鸿蒙端 Bug、功能建议与使用咨询请在[本仓提交 Issue](https://github.com/warecast/next-orca-harmony/issues/new/choose)；上游 Orca 桌面端或核心协议问题请前往 [`stablyai/orca`](https://github.com/stablyai/orca/issues/new/choose)。
