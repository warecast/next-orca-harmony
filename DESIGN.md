# PodPilot Design Principles

## Core vs. Adapter Architecture

- **Durable Substrate (`ui/`, `liveview/`, `formability/`, `notifications/`, `platform/`, `security/`)** must depend on narrow domain interfaces (`Host`, `Session`, `Approval`, `Terminal`, `Feed`, `UnifiedInboxItem`, `TerminalStreamDriver`, `BackendPlugin`) and capability flags, never backend-specific wire fields.
  - `ui/` (`AppTheme.ets`, `AppPrimitives.ets`, `AppFormRows.ets`, `AppIcons.ets`, `AppMotion.ets`, `AppSettingsShell.ets`, `AppSheet.ets`, `AppStatusIndicator.ets`) is a pure protocol-agnostic UI kit with zero `mobile/`, `backends/`, or `BotAvatarRegistry` imports.
  - `security/huks-secret-vault.ets` (with pure-TS `security/secret-envelope.ts`) is the single HUKS encryption substrate; no other file imports `@kit.UniversalKeystoreKit`.
  - `notifications/notification-delivery-policy.ts`, `notifications/local-notification-controller.ets`, `notifications/notification-route.ets`, and `application/terminal-font-scale.ts` are pure protocol-agnostic modules with zero `mobile/orca-mobile` imports.
  - `persistence/serialized-preferences.ets` centralizes serialized Preferences persistence.
- **Pluggable Backend Seam (`harmony/entry/src/main/ets/backends/core/` + `state/ShellStore.ets`)**:
  - `backend-types.ts`, `backend-registry.ts`, `backend-plugin.ts`, `backend-runtime-registry.ts`, and `backend-plugin-runtime.ets` define `BackendKind`, `BackendCapabilities`, `BackendPluginCore`, `BackendRuntimeRegistry`, and `BackendPlugin` so `orca`, `herdr`, `tmux`, and future protocols plug into one capability-driven shell.
  - `state/ShellStore.ets` is the sole `*Store.ets` under `state/` (protocol-agnostic shell store + `SettingsState` / `ShellChromeBridge` chrome delegation + `setDemoMode`); `app/bootstrap-backends.ets` and `app/ProtocolHostDispatcher.ets` serve as the composition roots.
  - `backends/core/ssh-host-store.ets`, `ssh-session-store-base.ets`, `ssh-session-store-helpers.ts`, `features/ssh/SshHostShell.ets`, `features/ssh/SshPairScreen.ets`, and `features/ssh/SshTerminalScreen.ets` unify SSH host storage, reconnect/attention/host-key handling, split-view host shell, pairing UI (with explicit verified `*Key` i18n fields), and live terminal UI across SSH-backed protocols (`herdr`, `tmux`, and pure `ssh` PTY).
  - Pure SSH PTY (`backends/ssh/` + `harmony/tailscale-go/pty_ssh_bridge.go` + `features/ssh/SshPtyHostScreen.ets`) provides direct interactive shell access over the shared Go SSH bridge and loopback WebSocket without requiring `hc` or `tmux`.
  - Multi-backend Unified LiveView & Widget coordinators (`application/multi-backend-liveview-coordinator.ts`, `application/multi-backend-widget-coordinator.ts`, `liveview/multi-backend-live-view.ts`, `ShellStore.collectExternalLiveViewItems`) surface active/needs-you/error items from Orca, Herdr, tmux, and SSH in one HarmonyOS LiveView capsule and Form Widget, forwarding `backend` in click `WantAgent` parameters.
  - Shared SSH transport (`harmony/tailscale-go/ssh_bridge.go`, `ssh-native-bridge.ets`, `ssh-host-config.ts`) centralizes Ed25519 keygen, TOFU host-key verification, `direct`/`tailscale` dialing, keepalive, and loopback WebSocket auth, paired with `TerminalOscObserver` (full OSC `7501` status spec, `osc7577-resume-parse.ts` for OSC `7577`, and OSC `52` clipboard) and ACP-aligned `backends/core/structured-agent-port.ts`.
- **Generic Settings & Route Decoupling**: 12 protocol-agnostic shell/settings files (`SettingsScreen`, `SettingsMenuSections`, `AppearanceSettings`, `ProtocolsSettings`, `SecuritySettings`, `TailscaleSettings`, `DemoModeSettings`, `AboutSettings`, `TabOrderSheet`, `BrowserScreen`, `OnboardingScreen`, `MeTabView`) depend exclusively on `ShellStore` (`ShellSettingsBridge`), while Orca-specific `NavDestination` routes live in `app/OrcaRouteDispatcher.ets`.
- **Single-Track Terminal Rendering**: `TerminalPane.ets`, `TerminalSurfaceView.ets`, and `terminal-surface-controller.ets` consume only `TerminalStreamDriver` (`stream`/`splitStream`) with zero `transport/direct-transport` or `session-command-service` imports.
- **Upstream Orca Protocol Boundary** is isolated inside `harmony/mobile-adapter/`, `harmony/entry/src/main/ets/backends/orca/` (`OrcaBackendStore`, `OrcaBackendPlugin`, `OrcaTerminalStreamDriver`, 7 `orca-*-store.ets` domain sub-stores, and 15 Orca-only services under `backends/orca/services/`), `harmony/entry/src/main/ets/protocol/`, and `harmony/entry/src/main/ets/transport/` (anchored by `AdapterRpcClient` in `rpc-client-port-adapter.ets`). Non-Orca backends under `backends/` must never import `mobile/orca-mobile`, `transport/direct-transport`, or `backends/orca/`.
- **Architecture Boundary Gate**: `harmony/scripts/architecture-boundary-regressions.mjs` enforces all 8 static invariants (zero concrete backend imports in shell/core, zero sentinel strings, single HUKS vault, terminal single-track, pure `ui/`, only `ShellStore.ets` allowed under `state/*Store.ets`, backend isolation including `backends/ssh/`, and generic settings purity) with negative self-tests.
- **Agent Protocol Reference & Admission Gate**: collected agent-oriented/remote-terminal protocol interfaces (`herdr`, `rex`, `OSC 7501/7577/52`, `ACP`, `Paseo`, `tmux -C`, `SSH PTY`) live in [harmony/docs/agent-protocol-interfaces.md](harmony/docs/agent-protocol-interfaces.md); every new protocol requires a read-only protocol spike before adding production code per [harmony/docs/protocol-admission-checklist.md](harmony/docs/protocol-admission-checklist.md).
- When a proposed feature is a volatile surface experiment rather than durable protocol/UX substrate, default to **Defer** instead of expanding core.

## Trade-off Priorities

- **Local-First > Cloud Convenience**: never add a hosted service for capabilities that can run directly between client and user host daemon.
- **Opt-in & Invisible**: experimental, high-protocol-version, or optional cloud/push features stay invisible and zero-traffic when unconfigured or unsupported by the paired desktop host.
- **Native Reliability > Feature Count**: prioritize multi-form-factor layout stability, reconnection determinism, and low memory overhead over chasing upstream tab proliferation.
- **Public Boundary > Automation Convenience**: keep ops prompts, signing keys, legal source files, and store screenshots outside the public repo.

## Testing & Verification Policy

- Commit automated regression gates in `harmony/scripts/` only for costly silent failures: protocol codecs, parsers, ArkWeb sandbox/security boundaries, persistence/migrations, layout budgets, and concurrency/state races.
- Validate UI changes across Phone portrait, Tablet landscape split view, and floating window resizing in both light and dark modes.
