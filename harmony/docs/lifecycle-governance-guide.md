# PodPilot HarmonyOS Lifecycle Governance Guide

This is the authoritative public single-source guide aligning PodPilot (`io.github.warecast.nextorca`) with official HarmonyOS **Design → Development → Release → Update** lifecycle gates.

> Public repository boundary: never store signing files, private keys, AGC credentials, ICP filing numbers, or machine-local paths in this guide or anywhere under Git. See [PRODUCT.md](../../PRODUCT.md) and [DESIGN.md](../../DESIGN.md) for product and architecture contracts.

```mermaid
flowchart TD
  D["1. Design: UX, A11y & Breakpoints"] --> V["2. Development: ArkUI V2, Lint & Tests"]
  V --> R["3. Release: Guard, CloudTest & Promote"]
  R --> U["4. Update: In-App, Rollout & Rollback"]
  U -->|APMS / Issues| D
```

---

## 1. Design — Multi-Form-Factor UX, Accessibility & Visual System

PodPilot targets `phone` and `tablet` (`deviceTypes: ['phone', 'tablet']`) with floating-window and foldable resizing preserved in layout logic (`minWindowWidth: 360`, `minWindowHeight: 480`, `preferMultiWindowOrientation: 'landscape_auto'`).

### Gates & Standards

| Area                      | Standard / Budget                                                                                                                                                                                                                                                                                                                             | Repo Enforcement / Probe                                                                                                                                  |
| :------------------------ | :-------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | :-------------------------------------------------------------------------------------------------------------------------------------------------------- |
| One-for-many breakpoints  | Responsive layouts across compact phone portrait, tablet landscape split view, and floating/foldable windows                                                                                                                                                                                                                                  | `harmony/entry/src/main/ets/ui/AppSheet.ets` (`metrics.isWideSquareWindow`), `AppTheme.ets`                                                               |
| Accessibility semantics   | Interactive controls expose meaningful `accessibilityRole`, `accessibilityLevel`, and `accessibilityText`; icons stay legible with `AppIconSize.MIN_FRAME = 12` vp and chevron `.constraintSize(...)`                                                                                                                                         | `harmony/scripts/contrast-accessibility-regressions.mjs`, `harmony/scripts/ui-ux-cloudtest-regressions.mjs`                                               |
| Touch target budget       | Primary interactive controls preserve a `>= 48 vp` effective `responseRegion` on compact and split layouts                                                                                                                                                                                                                                    | Manual Phone/Tablet QA + UxTestService probe                                                                                                              |
| Font scale safety         | Support system font scaling up to `2.0x` with safe caps/wrapping on dense headers, card badges, and tab bars to prevent truncation or overlap                                                                                                                                                                                                 | Device matrix QA at default, `1.3x`, and `2.0x`                                                                                                           |
| Motion, dark mode & cards | Full-screen transitions `>= 200 ms` (`220 / 260 / 300 ms` by form factor), `EdgeEffect.Spring` (`alwaysEnabled: true`) on vertical scrolls, light/dark modes, `WebDarkMode.Auto` in `BrowserScreen.ets`, and desktop + lockscreen cards (`OrcaWidget`, `OrcaQuickLaunchWidget`, `OrcaLockScreenWidget` `1*1`, `OrcaLockScreenLGWidget` `1*2`) | `harmony/scripts/app-motion-regressions.mjs`, `harmony/scripts/liveview-widget-design-regressions.mjs`, `harmony/scripts/ui-ux-cloudtest-regressions.mjs` |
| UxTestService probe       | Run official HarmonyOS UX inspection probes against release/debug builds to catch clipped text, contrast defects, and icon scaling issues before promotion                                                                                                                                                                                    | CloudTest UX suite + `node harmony/scripts/device-ui-stability-check.mjs`                                                                                 |

### Acceptance Criteria

- Verified on Phone portrait, Tablet landscape split view, and floating/split-screen window resizing in both light and dark modes.
- Zero sub-`12 vp` non-card `SymbolGlyph` literals, zero unguarded chevrons, and zero sub-`200 ms` full-screen transitions.
- Lockscreen cards keep `renderingMode: "singleColor"` and minimal non-sensitive metadata.

### Visual Assets & Store Screenshot Parity

Public visual assets follow a single-source contract verified by `harmony/scripts/showcase-assets-regressions.mjs` (also wired into `pnpm harmony:regression`):

- **R1 Glass icon set**: all 10 WebP assets (`ic_glass_{agent,bot,terminal,workspace,proto_orca,proto_herdr,proto_rex,proto_tmux,proto_ssh,proto_tailscale}.webp`) live under `harmony/entry/src/main/resources/base/media/` with no dark-mode duplication.
- **6-theme accent tokens & app icons**: `harmony/entry/src/main/ets/ui/app-accent-themes.ts` defines the 6 themed token palettes (`midnight`, `daylight`, `lagoon`, `aurora`, `sunrise`, `graphite`, plus `follow-icon`), paired 1:1 with `harmony/AppScope/resources/base/media/app_icon_<theme>.png`.
- **Sanitized store screenshots**: `docs/assets/store-screenshots/agc-ready/{phone,tablet}/01-feed.jpg..04-devices.jpg` carry demo-mode, metadata-stripped captures only; raw device captures, framed store composites, and machine-local paths never enter the public repository.
- **Boundary gate**: `showcase-assets-regressions.mjs` validates that every local image referenced in `README.md` exists, is non-empty, and never points to private or machine-local paths, alongside built-in negative self-tests.

---

## 2. Development — ArkUI V2, Static Quality, Privacy & Test Pyramid

### Gates & Standards

| Layer                           | Contract                                                                                                                                                                                                                                            | Command / File                                                                                                                                          |
| :------------------------------ | :-------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | :------------------------------------------------------------------------------------------------------------------------------------------------------ |
| ArkUI V2 & strict typing        | Strict ArkTS typing; avoid untyped object literals and stale by-value `@Builder` reactive state                                                                                                                                                     | `harmony/scripts/arkui-builder-param-regressions.mjs`                                                                                                   |
| Architecture boundaries         | Narrow domain ports (`BackendPlugin`), single `HuksSecretVault`, single-track terminal driver, pure `ui/` & `notifications/` layers                                                                                                                 | `harmony/scripts/architecture-boundary-regressions.mjs` (auto-run inside `pnpm harmony:regression`)                                                     |
| Code Linter                     | HarmonyOS Code Linter rules run locally and in CI (`run-codelinter.mjs` when DevEco Code Linter CLI is available in the workspace)                                                                                                                  | `codelinter` / `run-codelinter.mjs`                                                                                                                     |
| Controlled ArkGuard obfuscation | Enable Release obfuscation only with safe rules: **do not** enable `-enable-property-obfuscation` across JSON codecs, backend RPC payloads, or JS-bridge models; archive `nameCache.json` and `sourceMaps.map` for every Release build              | `harmony/entry/build-profile.json5`, `harmony/entry/obfuscation-rules.txt`, `harmony/scripts/release-artifact-guard.mjs --require-obfuscation`          |
| Staged deferred startup         | Keep cold-start critical path minimal; defer non-essential kit probes, secondary caches, and background sync until after first frame and privacy consent                                                                                            | `EntryAbility.ets`, `harmony/entry/src/main/ets/app/bootstrap-backends.ets`                                                                             |
| Opt-in `HiAppEvent` diagnostics | `hiAppEvent` (`APP_CRASH`, `APP_FREEZE`, etc.) stays **strictly opt-in**: disabled until the user consents to privacy policy AND explicitly enables diagnostics in Settings; local ring buffer only with endpoint/token redaction, zero auto-upload | `harmony/entry/src/main/ets/platform/diagnostic-log-service.ets`                                                                                        |
| Backup minimization             | Disable implicit cloud backup/restore of local workspace data and connection metadata (`allowToBackupRestore: false`)                                                                                                                               | `harmony/entry/src/main/resources/base/profile/backup_config.json`                                                                                      |
| Test pyramid                    | 1. Fast host regressions (`harmony/scripts/*-regressions.mjs`, Go unit tests in `harmony/tailscale-go/`)<br>2. LocalUnit / Hypium unit tests (`ohosTest` target)<br>3. Device smoke & multi-form-factor UI regression                               | `pnpm harmony:regression`<br>`go test ./...` (in `harmony/tailscale-go`)<br>`hvigorw assembleHap ... -p product=default -p buildMode=debug --no-daemon` |

### Core Local Verification Commands

```bash
node harmony/i18n/generate-i18n.mjs --check
pnpm harmony:regression
pnpm harmony:check-boundary
pnpm harmony:check-changelog
node harmony/scripts/release-artifact-guard.mjs --manifest-only --self-test
pnpm check:changed
pnpm harmony:dev -- --build-only
```

---

## 3. Release — Artifact Guards, Least-Privilege Compliance & Promote-Only Cadence

### Artifact & Security Gates

1. **Public repository boundary**: `pnpm harmony:check-boundary` blocks signing material (`.p12`, `.p7b`, `.cer`, `.storepass`, `.key`, `.pem`), prebuilt `.so` binaries under `harmony/entry/libs/`, machine-local `/Users/` paths, secret tokens, and unstripped image metadata.
2. **Release artifact guard**: `.github/workflows/harmony-release.yml` runs:
   ```bash
   node harmony/scripts/release-artifact-guard.mjs \
     --hap harmony/entry/build/default/outputs/default/entry-default-unsigned.hap
   ```
   Checks performed:
   - CalVer alignment between `harmony/AppScope/app.json5` (`versionName` / `versionCode`) and `harmony/CHANGELOG.md` (both Chinese and English sections present).
   - HAP/APP size budget (default `80 MiB`, configurable via `--max-mb <n>`).
   - Native library integrity: if `harmony/entry/libs/arm64-v8a/liborca_tsnet.so` exists, verifies ELF64 little-endian magic bytes and `EM_AARCH64` (`183`).
   - Release obfuscation config inspection (`--require-obfuscation` enforces `enable: true` and forbids unguarded `-enable-property-obfuscation`).
   - Built-in negative self-tests (`--self-test`).
3. **Changelog & supply-chain provenance**: `pnpm harmony:check-changelog` checks plain-text compliance (zh/en `<= 500` chars, no backticks, no bold markdown, no `#<num>` refs). GitHub Releases pin Actions by full 40-char SHA, use `permissions: {}` at top level, set `persist-credentials: false`, and publish SHA-256 checksums plus `actions/attest-build-provenance`.

### 7-Permission Floor & Privacy Contract

PodPilot strictly stays within **7 standard permissions** (zero restricted ACL permissions, enforced by `harmony/scripts/agc-ecosystem-kits-regressions.mjs`):

- `ohos.permission.INTERNET`
- `ohos.permission.GET_NETWORK_INFO`
- `ohos.permission.VIBRATE`
- `ohos.permission.ACCESS_BIOMETRIC`
- `ohos.permission.PRIVACY_WINDOW`
- `ohos.permission.DETECT_GESTURE`
- `ohos.permission.MICROPHONE` (requested only in-use for voice dictation)

Clipboard reads use temporary `PasteButton` authorization. Private keys and pairing secrets stay in HUKS-encrypted storage (`HuksSecretVault`).

### CloudTest 6 Suites, AppTest Promote-Only & App Linking

- **CloudTest 6 suites** (run on every major Release Candidate):
  1. Compatibility (phone, tablet, foldable across HarmonyOS 6.0 / API 20–26)
  2. Stability (Monkey / crash / AppFreeze)
  3. Performance (cold start, frame rate, jank)
  4. Power consumption (idle & background disconnect behavior)
  5. Security & privacy (permission timing, no pre-consent SDK init, TLS/TOFU)
  6. UX (layout clipping, dark mode, font scale, touch targets)
- **Multi-track release cadence & promote-only workflow**:
  - **Invited test (AppTest, default fast track)**: carries rapid feature iterations and same-day bugfix builds serially (avoiding concurrent unreviewed submissions) and retires superseded test builds once a fix is active.
  - **Public open test (on-demand)**: reserved for high-risk or milestone Release Candidates (e.g., ArkGuard obfuscation changes, new protocol backends, permission or widget/card entitlement updates, native `.so` upgrades) to gain stricter pre-release review and broader soak coverage. Routine small iterations skip public open test.
  - **Formal AppGallery release (`Promote-only`)**: weekly cadence promoting only a Release Candidate that soaked for `>= 24h` as an active test build; hotfixes are reserved strictly for P0 crashes, protocol breakage, data loss, or security/compliance defects.
- **App Linking (`https://podpilot.cn`)**:
  - `EntryAbility.skills` declares `domainVerify: true` for `https://podpilot.cn`.
  - `harmony/entry/src/main/ets/platform/app-linking-service.ets` parses deep links and safely attempts `deferredLink.popDeferredLink()`, degrading cleanly in environments where deferred linking is unavailable.

---

## 4. Update — In-App Updates, Migrations, Phased Rollout & Rollback Playbook

### In-App Update Check

- `harmony/entry/src/main/ets/platform/app-gallery-update-service.ets` calls `@kit.AppGalleryKit` `updateManager.checkAppUpdate(context)` and `showUpdateDialog(context)`.
- **Zero extra permissions**; sideloaded, unsigned, or store-less environments degrade gracefully to `unavailable`.
- Governance target: silent checks throttled to a `24h` cooldown; manual checks from **Settings → About** always query immediately and display status feedback.

### Idempotent Schema & Preferences Migrations

- Persisted stores (`persistence/settings-store.ets`, `persistence/host-store.ets`, `persistence/catalog-cache-store.ets`, `persistence/draft-store.ets`) must evolve via an idempotent versioned migration runner (`version-migration-runner`):
  - Re-running the same migration step produces the identical state with zero data loss.
  - Migrations never block cold start on network I/O and preserve backward compatibility with HUKS secret envelopes.
  - Every schema/migration change ships with a negative/idempotency regression script under `harmony/scripts/`.

### Phased Rollout SLA (`10% -> 50% -> 100%`)

For major protocol changes, embedded `liborca_tsnet.so` upgrades, entitlement updates, or Release obfuscation rollouts, use a 7-day rolling phased release:

| Stage   | Exposure | Minimum Soak | Go / Hold Gate                                                                               |
| :------ | :------- | :----------- | :------------------------------------------------------------------------------------------- |
| Stage 1 | `10%`    | `>= 24h`     | Crash, AppFreeze, OOM, and JS Error within thresholds; zero P0/P1 user reports               |
| Stage 2 | `50%`    | `>= 24h`     | No regression trend vs previous stable baseline; symbolicated APMS triage clean              |
| Stage 3 | `100%`   | Ongoing      | Archive `sourceMaps.map` + `nameCache.json` + `.so` symbols; retire superseded AppTest build |

### APMS Health Thresholds & 3-Step Rollback Playbook

Monitor these HarmonyOS APMS metrics throughout every rollout window:

| Metric                          | Warning (Hold Rollout)  | Critical (Immediate Suspend) |
| :------------------------------ | :---------------------- | :--------------------------- |
| Crash-free session rate         | `< 99.5%`               | `< 99.0%`                    |
| AppFreeze rate                  | `>= 0.2%`               | `>= 0.5%`                    |
| OOM / abnormal termination rate | `>= 0.2%`               | `>= 0.5%`                    |
| Uncaught JS / ArkTS error spike | `>= 2x` previous stable | `>= 5x` previous stable      |

**3-Step Rollback Playbook**:

1. **Suspend rollout**: Pause active phased distribution immediately (`SUSPEND`) so no additional users receive the faulty build.
2. **Rollback version**: If the regression affects already-updated users and cannot be hotfixed safely within SLA, trigger version rollback in AppGallery Connect Console.
3. **Hotfix & postmortem**: Ship the minimal fix on `main`, pass `pnpm harmony:regression`, `pnpm harmony:check-boundary`, and `release-artifact-guard.mjs`, archive fresh symbols (`nameCache.json` + `sourceMaps.map` + `.so`), add a regression guard in `harmony/scripts/`, and promote after smoke verification.
