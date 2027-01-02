# PodPilot Architecture v2 Specification

Status: **Verified on `refactor/arch-v2` (ready for review/merge)**
Base: `v2027.1.1` (`acdc5caba0`)

## 1. Mission

Transform `PodPilot` from an Orca-centric 6-tab shell with bolted-on external protocols into a **capability-first, protocol-agnostic HarmonyOS NEXT client** where every protocol (`Orca`, `Herdr`, `tmux`, `Rex`, pure `SSH`, and future open protocols such as ACP/T3 Code) adapts into 7 top-level capabilities:

1. **Unified Agent Awareness** — `AgentSnapshot` + `NeedYouAction` (`permission`, `question`, `input`, `auth`, `error`, `general`), normalized from protocol-native events, `OSC 7501`, and `OSC 0/2/9/99/777`.
2. **Cross-Module Workspace System** — `WorkspaceRef` (host, canonical path, repo, branch, worktree) serving as a first-class grouping & filter axis across Inbox, Workspaces, Code, and Terminals.
3. **Mobile Code Management** — Heeler/Alma-inspired workbench combining full-protocol local Git (`SourceControlPort` including Go SSH read-only Git for `tmux`/`SSH`/`Rex`) with zero-manual-repo-pick GitHub auto-discovery (`origin` remotes + `involves:@me` / `review-requested:@me`).
4. **Multi-Protocol Adaptation** — Narrow capability ports + `BackendRuntimeRegistry` with zero concrete backend leakage into shell views.
5. **HarmonyOS Native Reminders** — Notifications, LiveView, and Form Widgets owned directly by the protocol-agnostic core (`NativeReminderPublisher`), working even when zero Orca hosts are paired.
6. **Protocol-Specific Extensions** — `Opt-in & Invisible` `ProtocolExtensionRegistry` so protocol-unique perks (e.g. Orca `Bots`, `Usage`) appear only when that protocol is paired.
7. **Terminal & `libghostty`** — Zero Orca coupling in `TerminalPane`, narrow `TerminalSurfaceAdapter` seam (Route B `libghostty-ohos` active, ArkWeb fallback, Route C `podpilot-ghostty-vt` swappable later), plus context-aware `AgentTuiActionBar`.
8. **Dedicated PodPilot Icon Set** — `ui/icons/AppIconRegistry.ets` + `PodPilotIcon.ets` + 23 clean-room pure-fill `ic_pp_*.svg` vector assets under `resources/base/media/` (`24x24`, `fill="#000000"`, zero `stroke=`/`currentColor`/`fill="none"`, monochrome tintable via ArkUI `Image.fillColor(...)`).

## 2. Top-Level 4-Tab Information Architecture

| Tab Slot | ID           | Label (zh / en)     | Icon              | Responsibility                                                                                                                                                     |
| -------- | ------------ | ------------------- | ----------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| 0        | `inbox`      | 动态 / Pulse        | `ic_pp_pulse`     | Unified Agent Awareness inbox (`Need You` > `Working` > `Error` > `Recent Done`), global workspace/protocol filter pills, direct structured actions when supported |
| 1        | `workspaces` | 工作区 / Workspaces | `ic_pp_workspace` | Cross-protocol Project/Worktree cards with host + protocol badge, branch, active Agents, quick terminal launch & Code shortcut                                     |
| 2        | `code`       | 代码 / Code         | `ic_pp_code`      | Heeler/Alma-style workbench: Local Git Changes/Branch/Diff/Commit + zero-pick GitHub PRs/CI/Issues + 1-tap handoff to Agent                                        |
| 3        | `devices`    | 设备 / Devices      | `ic_pp_devices`   | Multi-protocol Host Directory + Tailscale/Network + Protocol Extensions (Orca Bots/Usage visible only when Orca paired) + Settings                                 |

> **HarmonyOS Native Craft Invariant**: Bottom navigation MUST retain `HdsTabs` + `HomeTabsFloatingModifier` (`barFloatingStyle` + `hdsMaterial.MaterialType.ADAPTIVE` + `MaterialLevel.SMOOTH` on API >= 23, `BlurStyle.COMPONENT_THICK` fallback). Plain non-glass `Tabs` is forbidden.

## 3. Target Architecture

```mermaid
flowchart TD
  UI["4-Tab Glass Shell & Dedicated Icons\nInbox / Workspaces / Code / Devices"] --> CORE["PodPilot Core (ShellStore)\nZero Orca / Concrete Backend Coupling"]
  OS["OS Reminders\nNotifications / LiveView / Widgets"] --> CORE
  CORE --> AWARE["AgentAwarenessEngine\nAgentSnapshot + NeedYouAction"]
  CORE --> WS["WorkspaceRegistry\nProject / Worktree / Path"]
  CORE --> CODE["Code Workbench\nLocal Git + Zero-Pick GitHub"]
  CORE --> TERM["TerminalSurfaceAdapter\nAgentTuiActionBar + libghostty"]
  CORE --> EXT["ProtocolExtensionRegistry\nOpt-in & Invisible (Bots / Usage)"]
  AWARE --> PORTS["Narrow Capability Ports"]
  WS --> PORTS
  CODE --> PORTS
  TERM --> PORTS
  EXT --> PORTS
  PORTS --> ORCA["Orca Adapter"]
  PORTS --> HERDR["Herdr Adapter"]
  PORTS --> TMUX["tmux / SSH Adapter"]
  PORTS --> REX["Rex Adapter"]
```

## 4. Agent Awareness & Reminder Statechart

```mermaid
flowchart TD
  SRC(["Protocol Event / OSC 7501 / 0 / 2 / 9 / 99"]) --> NORM["Signal Normalizer\nPriority: Structured > 7501 > OSC Title/Notify"]
  NORM --> SNAP["AgentSnapshot + NeedYouAction\nBound to WorkspaceRef"]
  SNAP --> POLICY{"Notify?\nDedup + Foreground Suppress"}
  POLICY -->|"Suppress"| INBOX["Update Inbox & Badge Only"]
  POLICY -->|"Publish"| REM["Notification / LiveView / Widget\n(Actionable NeedYou Summary)"]
  REM -->|"Tap / Reopen"| ROUTE["Route Restore\nSingleFlight gen++"]
  INBOX --> ROUTE
  ROUTE -->|"canSubmitDirectly = true"| CARD["Structured Action Card"]
  ROUTE -->|"Terminal-only stream"| TUI["Open libghostty + TUI Action Bar"]
  CARD -->|"Cancel"| INBOX
  CARD -->|"Double-tap Submit"| GUARD["Generation Guard\nDrop Stale Receipt"]
  GUARD -->|"Timeout / Offline"| RETRY["Keep Pending + Reconcile"]
  RETRY -->|"Network Restored"| NORM
  GUARD -->|"Confirmed"| DONE(["Resolved & Withdraw Reminder"])
```

## 5. Hard Invariants

1. **Upgrade Compatibility (`v2027.1.1`)**: Bundle ID (`io.github.warecast.nextorca`), 5 OS Ability names (`OrcaFormAbility`, `OrcaLiveViewCardAbility`, `OrcaInsightIntentExecutor`, `OrcaWidgetCard`, `OrcaQuickLaunchCard`), 7 standard permissions, HUKS key aliases, AAD prefixes, AES-256-GCM envelopes, and Preferences store names remain byte-for-byte unchanged.
2. **Core Decoupling**: `state/`, `application/`, `features/home/`, `features/code-host/`, `features/source-control/`, `features/terminal/`, and `ui/` have 0 direct imports of `OrcaBackendStore` or `mobile/orca-mobile`.
3. **Native Glass & Alignment**: `HdsTabs` floating glass bar preserved; `AppFormRows` / `AppSettingsShell` enforce `VerticalAlign.Center`.
4. **Safety**: Non-structured terminal streams never fabricate RPC submissions; SSH read-only Git uses allowlisted commands with strict ref sanitization; GitHub tokens live only in `HuksSecretVault` and are redacted in all errors/logs.
5. **Public Boundary**: No signing material, prebuilt `.so`/`.a`, `oh_modules/`, real host data, tokens, or unredacted screenshots enter Git.

## 6. Phased Rollout Waves

- **Wave 0**: Worktree bootstrap, this spec, PodPilot Icon Set (`ic_pp_*.svg` + `AppIconRegistry` + `PodPilotIcon`), and `ui-native-craft-regressions.mjs` gate.
- **Wave 1**: Core inversion (`ShellStore` owns settings/chrome/reminders), pure-TS `AgentAwarenessEngine` + extended `OSC 0/2/9/99/777` parsing, `NativeReminderPublisher`.
- **Wave 2**: `WorkspaceRegistry`, `ProtocolExtensionRegistry`, 4-Tab glass IA (`Inbox` / `Workspaces` / `Code` / `Devices`), settings alignment & icon migration.
- **Wave 3**: Go SSH read-only Git bridge (`git_ssh_read.go`), `SshSourceControlAdapter`, zero-manual-repo-pick GitHub auto-discovery, Heeler/Alma-style `CodeWorkbenchTab`.
- **Wave 4**: Terminal Orca-decoupling (`terminal-key-encoder.ts`, `terminal-surface-adapter.ts`), `AgentTuiActionBar`, Route B `libghostty` polish & `PasteButton` compliance.
- **Wave 5**: Full automated gate + Real Tablet (`88V0226724004854`) fullscreen & floating phone-width QA (Light & Dark Demo Mode) + `Mate 90 Pro` emulator probe.

## 7. Verified Metrics & QA Summary

- **Automated Gate**:
  - `pnpm harmony:regression`: PASS (434 files checked, 9 architecture boundary rules + Prove-It-Fails self-tests, 23 pure-fill `ic_pp_*.svg` icons, 4-Tab default IA: `feed`, `workspaces`, `code`, `me`).
  - `pnpm harmony:check-boundary`: PASS (42,560 paths checked).
  - `node harmony/i18n/generate-i18n.mjs --check`: PASS (3,091 keys, 11 locales).
  - `go test ./...` (`harmony/tailscale-go`): PASS (0.648s; Go SSH read-only Git bridge + `build_ohos.sh` arm64 `.so` verified, gitignored).
  - `pnpm check:changed`: PASS (91 changed files; `format`, `oxlint`, `changed-code quality`).
  - `ORCA_BACKGROUND_LAUNCH=1 pnpm harmony:dev -- --build-only`: BUILD SUCCESSFUL (`entry-default-signed.hap`, 46M, ArkTS compile 3.4s, total 7.1s).
- **Real Tablet QA (`88V0226724004854`, HarmonyOS, Demo Mode, Light & Dark)**:
  - `device-qa.mjs smoke`: PASS (`3036x1952`, `scale: 1`).
  - `device-qa.mjs responsive --mode full`: PASS (`minControlHeight: 82`).
  - `device-qa.mjs responsive --mode floating`: PASS (`1006x1788`, `scale: 0.790258`, `minControlHeight: 93`).
  - `hilog` audit: 0 `THREAD_BLOCK`, 0 `APP_INPUT_BLOCK`, 0 `JS_ERROR`, 0 `CPP_CRASH`, 0 `READ_PASTEBOARD`.
  - Defects caught & fixed in QA loop:
    1. `orca-backend-store.ets`: `setActiveTab`/`tabLabel` clamped at `5` instead of `6` (`HOME_TAB_CODE`), causing the floating sidebar toggle to overlap `代码`; fixed clamp + added `sidebarButtonOverlay` defense-in-depth in `CodeWorkbenchTab.ets`.
    2. `ic_pp_*.svg` (23 assets): `stroke="currentColor"` + `fill="none"` rendered black strokes & solid blue fills under ArkUI `Image.fillColor(...)`; converted all 23 SVGs to pure `fill="#000000"` contours (CW outer + CCW inner) with regression guards.
- **DevEco Phone Emulator (`Mate 90 Pro`, `127.0.0.1:5555`, arm64 API 26.0.1)**:
  - Booted headless (`bootevent.boot.completed=true`), `hdc shell` reachable (`3.8G` free), **but** `hdc file send` / stdin piping timed out (`RC=124`) on `-noWindow` emulator. Cleanly shut down via `Emulator -stop "Mate 90 Pro"`; phone-width layout verified via Tablet floating window (`1006x1788`, `scale: 0.79`).
