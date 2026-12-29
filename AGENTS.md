# Repository Scope

- Primary surfaces in this repository are `harmony/` (ArkTS/ArkUI client, `harmony/mobile-adapter/`, `harmony/tailscale-go/`, `harmony/i18n/`, `harmony/scripts/`) and `cloud/apps/push/` (HMS push gateway).
- `src/`, `mobile/`, `docs/` (outside `harmony/`), and root `package.json` are upstream `stablyai/orca` baseline — avoid unnecessary edits there.
- Product boundaries, non-goals, and release cadence: [PRODUCT.md](PRODUCT.md).
- Core vs. adapter architecture and trade-off priorities: [DESIGN.md](DESIGN.md).

# Checks

- `pnpm check:changed`: format, lint, and changed-code quality (cached; never use `--no-verify`).
- `pnpm harmony:regression`: HarmonyOS regression suite.
- `pnpm harmony:check-boundary`: public-repository boundary guard (blocks signing materials, secrets, prebuilt `.so` binaries, and machine-local paths).
- `node harmony/i18n/generate-i18n.mjs --check`: run when UI copy or locales change.
- `pnpm -C cloud --filter @orca-cloud/push test`: run when `cloud/apps/push/` changes.
- `go test ./...` inside `harmony/tailscale-go`: run when the Go bridge changes.
- Run checks in the foreground with `timeout 900`; watch CI with `gh pr checks --watch` or `gh run watch <id> --compact --exit-status`.

# Build & Device Validation

- Build HarmonyOS HAP with `pnpm harmony:dev -- --build-only` (or `hvigorw assembleHap -p product=default -p buildMode=debug --no-daemon` inside `harmony/`).
- Validate UI changes across Phone portrait, Tablet landscape split view, and floating window / split-screen resizing, in both light and dark modes.
- Never commit real host data, private IPs, tokens, pairing codes, raw logs, or unredacted screenshots.

# Testing Policy

- Prove UI/runtime changes by running the app or scripts rather than committing low-value UI tests.
- Commit regression checks in `harmony/scripts/` for costly silent regressions: protocol/codecs, parsers, security/ArkWeb sandbox boundaries, persistence/migrations, layout budget invariants, and concurrency/state races.

# Code Style & ArkTS Conventions

- Reuse existing code before reimplementing.
- Keep comments concise (1 line when possible, explaining why rather than how).
- Name files after their concrete domain concept; avoid vague names like `helpers`, `utils`, `common`, or `misc`.
- Respect ArkTS / ArkUI V2 strict typing: avoid untyped object literals and stale by-value `@Builder` reactive state.

# First-Class Citizens

1. Multi-form-factor HarmonyOS UI (Phone, Tablet split view, Foldable / Floating window)
2. Network paths: LAN direct, embedded `liborca_tsnet.so`, encrypted relay, and offline queue
3. Public open-source & trademark boundaries (`TRADEMARK.md`, `NOTICE`, `.github/SECURITY.md`)
