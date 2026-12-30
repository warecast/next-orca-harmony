# Contributing to PodPilot (HarmonyOS)

Thanks for contributing to **PodPilot** (`warecast/next-orca-harmony`), an independent open-source multi-protocol HarmonyOS client (Remote Terminal & Agent Manager) supporting Orca, Herdr, tmux, and extensible backends. Issues and pull requests in **Chinese or English** are both welcome.

Found a security vulnerability? Do not open a public issue or PR; report it privately as described in [`SECURITY.md`](./SECURITY.md).

## Scope & Upstream Boundary

- **Active surfaces in this repository**: `harmony/` (ArkTS/ArkUI multi-protocol client including `backends/core`, `orca`, `herdr`, `tmux`, `harmony/mobile-adapter/`, `harmony/tailscale-go/` shared SSH/`tsnet` bridge, `harmony/i18n/`, `harmony/scripts/`) and `cloud/apps/push/` (HMS push gateway).
- **Upstream baseline**: `src/`, `mobile/`, `docs/` (outside `harmony/`), and root `package.json` track [`stablyai/orca`](https://github.com/stablyai/orca). Please file Orca desktop app or Orca core protocol bugs/requests upstream at [`stablyai/orca`](https://github.com/stablyai/orca/issues/new/choose).

## Local Setup

Install:

- Node.js 24 and the `pnpm` version specified by `packageManager` in [`package.json`](../package.json)
- DevEco Studio and HarmonyOS SDK (`API 20+` / HarmonyOS `6.0+`)
- Optional: Go 1.27+ and the DevEco OHOS NDK only if rebuilding `harmony/tailscale-go/` (`liborca_tsnet.so`)

```bash
pnpm install
pnpm harmony:doctor
pnpm harmony:dev -- --build-only
pnpm harmony:dev
```

## Branch Naming

Use a clear, descriptive branch name reflecting the change, such as `feat/terminal-key-layout`, `fix/composer-effort-bar`, `docs/update-contributing`, or `chore/cleanup-templates`. Avoid vague names like `test`, `misc`, or `changes`.

## Code & UI Guidelines

- Keep changes scoped to `harmony/` or `cloud/apps/push/` unless an upstream baseline change is explicitly required.
- Avoid gratuitous edits to upstream baseline files (`src/`, `mobile/`, root `package.json`, and `docs/`).
- Support all HarmonyOS form factors and modes: Phone portrait, Tablet landscape split view, floating window / split-screen resizing, and light/dark mode.
- Keep `harmony/i18n/locales/zh/` and `harmony/i18n/locales/en/` in sync and regenerate generated files with `node harmony/i18n/generate-i18n.mjs`.
- Never commit signing materials, private credentials, tokens, pairing codes, unredacted logs, or machine-local paths.
- Reuse existing modules before adding parallel logic, and name files after their concrete domain concept rather than generic names like `helpers`, `utils`, `common`, or `misc`.

## Checks Before Opening a PR

Run the checks relevant to your changes:

```bash
pnpm check:changed
pnpm harmony:regression
pnpm harmony:check-boundary
node harmony/i18n/generate-i18n.mjs --check   # if UI copy or locales changed
pnpm harmony:dev -- --build-only
```

Regression scripts in `harmony/scripts/` focus on logic where silent regressions are costly: protocol/codecs, parsers, security/ArkWeb sandbox boundaries, layout budget invariants, and concurrency/state invariants. For UI or interaction changes, verify directly on device or emulator.

## Pull Requests

Fill in [`.github/pull_request_template.md`](./pull_request_template.md), explain what changed and why, link any related issue, and include redacted before/after screenshots or screen recordings for UI changes. Keep each PR focused on one topic.

Version bumps (`harmony/AppScope/app.json5`), tags, and releases are maintainer-managed. Do not include release version changes unless asked. User-facing release note entries in `harmony/CHANGELOG.md` follow [`harmony/RELEASE_NOTES_TEMPLATE.md`](../harmony/RELEASE_NOTES_TEMPLATE.md).

## Getting Help

Open an [issue](https://github.com/warecast/next-orca-harmony/issues/new/choose) for PodPilot HarmonyOS bugs, feature requests, or usage questions. For upstream Orca desktop/core questions, use [`stablyai/orca`](https://github.com/stablyai/orca/issues/new/choose).
