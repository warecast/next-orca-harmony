# PodPilot Design Principles

## Core vs. Adapter Architecture

- **Durable Substrate (`ui/`, `liveview/`, `formability/`, `notifications/`, `platform/`, `security/`)** must depend on narrow domain interfaces (`Host`, `Session`, `Approval`, `Terminal`, `Feed`, `UnifiedInboxItem`, `TerminalStreamDriver`, `BackendPlugin`) and capability flags, never backend-specific wire fields.
  - `ui/` (`AppTheme.ets`, `AppPrimitives.ets`, `AppFormRows.ets`, `AppIcons.ets`, `AppMotion.ets`, `AppSettingsShell.ets`, `AppSheet.ets`, `AppStatusIndicator.ets`) is a pure protocol-agnostic UI kit with zero `mobile/`, `backends/`, or `BotAvatarRegistry` imports.
  - `security/huks-secret-vault.ets` (with pure-TS `security/secret-envelope.ts`) is the single HUKS encryption substrate; no other file imports `@kit.UniversalKeystoreKit`.
  - `notifications/notification-delivery-policy.ts`, `notifications/local-notification-controller.ets`, `notifications/notification-route.ets`, and `application/terminal-font-scale.ts` are pure protocol-agnostic modules with zero `mobile/orca-mobile` imports.
  - `persistence/serialized-preferences.ets` centralizes serialized Preferences persistence.
- **Pluggable Backend Seam (`harmony/entry/src/main/ets/backends/core/` + `state/ShellStore.ets`)**:
  - `backend-types.ts`, `backend-registry.ts`, `backend-plugin.ts`, `backend-runtime-registry.ts`, and `backend-plugin-runtime.ets` define `BackendKind`, `BackendCapabilities`, `BackendPluginCore`, `BackendRuntimeRegistry`, and `BackendPlugin` so `orca`, `herdr`, `tmux`, `ssh`, `rex`, and future protocols plug into one capability-driven shell.
  - `state/ShellStore.ets` is the sole `*Store.ets` under `state/` (protocol-agnostic shell store + `SettingsState` / `ShellChromeBridge` chrome delegation + `setDemoMode`); `app/bootstrap-backends.ets` and `app/ProtocolHostDispatcher.ets` serve as the composition roots.
  - `backends/core/ssh-host-store.ets`, `ssh-session-store-base.ets`, `ssh-session-store-helpers.ts`, `features/ssh/SshHostShell.ets`, `features/ssh/SshPairScreen.ets`, and `features/ssh/SshTerminalScreen.ets` unify SSH host storage, reconnect/attention/host-key handling, split-view host shell, pairing UI (with explicit verified `*Key` i18n fields), and live terminal UI across SSH-backed protocols (`herdr`, `tmux`, pure `ssh` PTY, and `rex`).
  - Pure SSH PTY (`backends/ssh/` + `harmony/tailscale-go/pty_ssh_bridge.go` + `features/ssh/SshPtyHostScreen.ets`) provides direct interactive shell access over the shared Go SSH bridge and loopback WebSocket without requiring `hc` or `tmux`.
  - Rex `1.0.1` (`backends/rex/` + `harmony/tailscale-go/rex_ssh_bridge.go` + `features/rex/RexHostScreen.ets`) connects over the shared Go SSH Unix-socket proxy to `rex.control.v1` and `rex.data.terminal.v1` with `terminal.format` seeding and `RexTerminalStreamFilter`.
  - Multi-backend Unified LiveView & Widget coordinators (`application/multi-backend-liveview-coordinator.ts`, `application/multi-backend-widget-coordinator.ts`, `liveview/multi-backend-live-view.ts`, `ShellStore.collectExternalLiveViewItems`) surface active/needs-you/error items from Orca, Herdr, tmux, SSH, and Rex in one HarmonyOS LiveView capsule and Form Widget, forwarding `backend` in click `WantAgent` parameters.
  - Shared SSH transport (`harmony/tailscale-go/ssh_bridge.go`, `ssh-native-bridge.ets`, `ssh-host-config.ts`) centralizes Ed25519 keygen, TOFU host-key verification, `direct`/`tailscale` dialing, keepalive, and loopback WebSocket auth, paired with `TerminalOscObserver` (full OSC `7501` status spec, `osc7577-resume-parse.ts` for OSC `7577`, and OSC `52` clipboard) and ACP-aligned `backends/core/structured-agent-port.ts`.
- **Generic Settings & Route Decoupling**: 13 protocol-agnostic shell/settings files (`SettingsScreen`, `SettingsMenuSections`, `AppearanceSettings`, `TerminalSettings`, `ProtocolsSettings`, `SecuritySettings`, `TailscaleSettings`, `DemoModeSettings`, `AboutSettings`, `TabOrderSheet`, `BrowserScreen`, `OnboardingScreen`, `MeTabView`) depend exclusively on `ShellStore` (`ShellSettingsBridge` + `SettingsState`), while Orca-specific `NavDestination` routes live in `app/OrcaRouteDispatcher.ets` and Orca host terminal auto-restore lives in `features/settings/OrcaTerminalAutoRestoreSection.ets` (mounted inside `OrcaSettings.ets`).
- **Single-Track Terminal Rendering**: `TerminalPane.ets`, `TerminalSurfaceView.ets`, and `terminal-surface-controller.ets` consume only `TerminalStreamDriver` (`stream`/`splitStream`) with zero `transport/direct-transport` or `session-command-service` imports.
- **Upstream Orca Protocol Boundary** is isolated inside `harmony/mobile-adapter/`, `harmony/entry/src/main/ets/backends/orca/` (`OrcaBackendStore`, `OrcaBackendPlugin`, `OrcaTerminalStreamDriver`, 7 `orca-*-store.ets` domain sub-stores, and 28 Orca-only services under `backends/orca/services/`), `harmony/entry/src/main/ets/protocol/`, and `harmony/entry/src/main/ets/transport/` (anchored by `AdapterRpcClient` in `rpc-client-port-adapter.ets`). Non-Orca backends under `backends/` must never import `mobile/orca-mobile`, `transport/direct-transport`, or `backends/orca/`.
- **Architecture Boundary Gate**: `harmony/scripts/architecture-boundary-regressions.mjs` enforces all 9 static invariants (zero concrete backend imports in shell/core, zero sentinel strings, single HUKS vault, terminal single-track, pure `ui/`, only `ShellStore.ets` allowed under `state/*Store.ets`, backend isolation including `backends/ssh/` and `backends/rex/`, generic settings purity across 13 files, and `features/source-control/` + `features/code-host/` purity from Orca/`DirectTransport`) with negative self-tests (434 files checked).
- **PodPilot Vector Icon Contract**: All 23 `harmony/entry/src/main/resources/base/media/ic_pp_*.svg` icons are pure fill-only (`fill="#000000"`, zero `stroke=`, zero `currentColor`, zero `fill="none"`) because ArkUI `Image.fillColor(...)` rewrites SVG `fill` attributes rather than `stroke`; `ui-native-craft-regressions.mjs` enforces this contract.
- **Agent Protocol Reference & Admission Gate**: collected agent-oriented/remote-terminal protocol interfaces (`herdr`, `rex`, `OSC 7501/7577/52`, `ACP`, `Paseo`, `tmux -C`, `SSH PTY`) live in [harmony/docs/agent-protocol-interfaces.md](harmony/docs/agent-protocol-interfaces.md); every new protocol requires a read-only protocol spike before adding production code per [harmony/docs/protocol-admission-checklist.md](harmony/docs/protocol-admission-checklist.md).
- When a proposed feature is a volatile surface experiment rather than durable protocol/UX substrate, default to **Defer** instead of expanding core.

## Selective Upstream Sync & Protocol Port Contract

- **4-Tier Selective Upstream Sync Policy (`stablyai/orca`)**:
  - **Tier A — Must-Follow (Orca Wire Compatibility)**: handshake/E2EE, RPC `reply-readers`, push/notification payloads, terminal key/input encoding fixes, and `harmony/mobile-adapter/` ABI checks that keep paired Orca desktop hosts compatible.
  - **Tier B — Selective Extraction (Shared Substrate)**: protocol-agnostic engineering improvements (e.g., terminal input ownership, structured failure copy, Markdown/sandbox fixes) ported into `harmony/` shared layers so all backends benefit.
  - **Tier C — Explicit Skip**: Orca-only UI redesigns, account/usage cards, React Native component refactors, and tab proliferation.
  - **Tier D — Protocol-First Admission**: new protocols enter via [harmony/docs/protocol-admission-checklist.md](harmony/docs/protocol-admission-checklist.md) 6-dimension read-only spike → adapter implementing narrow ports → codec & boundary regressions.
- **6 Narrow Capability Ports** mapping PodPilot user features to upstream protocols:
  1. `BackendPluginCore` (host discovery, stats, lifecycle, inbox & widget aggregation) — **ready**.
  2. `TerminalStreamDriver` + `TerminalOscObserver` (OSC `7501`/`7577`/`52`, single-track terminal rendering) — **ready**.
  3. `BackendAttentionEvent` + `UnifiedInboxItem` + `notification-content-builder.ts` (Feed, notifications, LiveView, widgets) — **ready**.
  4. `StructuredAgentPort` (ACP-aligned chat & permission requests) — **defined, UI wiring planned P1**.
  5. `WorkspaceFilePort` (workspace files & diffs) — **planned P2**.
  6. `TerminalAttachmentPort` (remote file/attachment transfer) — **planned P2**.

## Trade-off Priorities

- **Local-First > Cloud Convenience**: never add a hosted service for capabilities that can run directly between client and user host daemon.
- **Opt-in & Invisible**: experimental, high-protocol-version, or optional cloud/push features stay invisible and zero-traffic when unconfigured or unsupported by the paired desktop host.
- **Native Reliability > Feature Count**: prioritize multi-form-factor layout stability, reconnection determinism, and low memory overhead over chasing upstream tab proliferation.
- **Public Boundary > Automation Convenience**: keep ops prompts, signing keys, legal source files, and store screenshots outside the public repo.

## Testing & Verification Policy

- Commit automated regression gates in `harmony/scripts/` only for costly silent failures: protocol codecs, parsers, ArkWeb sandbox/security boundaries, persistence/migrations, layout budgets, and concurrency/state races.
- Validate UI changes across Phone portrait, Tablet landscape split view, and floating window resizing in both light and dark modes.
