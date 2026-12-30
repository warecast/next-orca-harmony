# New Protocol Admission & Integration Checklist

Use this checklist before adding any new backend protocol (e.g., Rex, Paseo, or Zellij) to PodPilot. For collected wire interfaces across Herdr, Rex, OSC 7501/7577, ACP, Paseo, tmux, and pure SSH PTY, see [agent-protocol-interfaces.md](./agent-protocol-interfaces.md).

## 1. Read-Only Protocol Spike Gate

- Evaluate all 6 dimensions and record an `Adopt / Adapt / Defer` verdict before writing production code:
  1. Transport, authentication, encryption, and Tailscale/LAN reachability
  2. Session / workspace / pane topology mapping
  3. Agent status & approval/question semantics
  4. Terminal streaming, resize, replay, and flow control
  5. Workspace files, diffs, and attachments (optional for MVP)
  6. Offline push & LiveView integration constraints
- Verify license boundaries: `harmony/` is **Apache-2.0**. Never copy code from GPL/AGPL or proprietary clients; clean-room implement from documented protocol specs or captured test fixtures.
- Confirm at least one live server or verified trace fixture is available before enabling the driver.

## 2. Transport Seam Selection

- **SSH-backed protocols** (`herdr`, `tmux`, `ssh` PTY, or future CLI bridges): add an `sshModeHandler` in `harmony/tailscale-go/` and register it in `sshBridgeManager` (`harmony/tailscale-go/ssh_bridge.go`). Reuse Ed25519 keygen, password + key bootstrap, TOFU host-key checks, keepalive, and bearer-gated loopback WebSocket auth.
- **Direct / Tailnet WebSocket protocols** (e.g., future `rex` over `tsnet`): reuse `embeddedTailscaleService` tunnel forwarding and LAN dial paths without duplicating `tsnet` lifecycle code.
- **Never** add a central cloud service for capabilities that run directly between client and user host.

## 3. ArkTS Backend Registration

- Add a `BackendKind` constant and `BackendDescriptor` with explicit `BackendCapabilities` in `harmony/entry/src/main/ets/backends/core/backend-types.ts`.
- Implement `BackendPlugin` (`harmony/entry/src/main/ets/backends/core/backend-plugin-runtime.ets`) wrapping your backend store, exposing `listHosts()`, `getHostStats()`, `collectInboxItems()`, `collectWidgetFocusItems()`, `getTerminalDriver()`, and (for SSH modes) `getSshPairConfig()`, `getSshPairActions()`, and `getSshTerminalActions()`.
- Register the plugin in `harmony/entry/src/main/ets/app/bootstrap-backends.ets` (composition root) and keep `enabled: false` until the driver, UI wiring, and automated regressions pass (`Opt-in & Invisible`).
- For SSH-backed modes, reuse `SshHostStore`, `SshSessionStoreBase` helpers, `features/ssh/SshHostShell.ets` (`SshHostSplitShell`), `features/ssh/SshPairScreen.ets` (declare explicit verified `titleKey` / `editTitleKey` / `submitKey` / `keyCopiedKey` / `connectFailedKey` in `getSshPairConfig()`), and `features/ssh/SshTerminalScreen.ets` instead of cloning pair/terminal screens; route via `ROUTE_PROTOCOL_PAIR` / `ROUTE_PROTOCOL_HOST` / `ROUTE_PROTOCOL_TERMINAL` (`ProtocolHostDispatcher.ets`).

## 4. Narrow Domain Port Compliance

- Files under `harmony/entry/src/main/ets/backends/<proto>/` must **never** import `mobile/orca-mobile`, `transport/direct-transport`, or `backends/orca/`.
- Shell/core modules (`state/ShellStore.ets`, `state/FeedStore.ets`, `navigation/`, `features/home/`, `features/hosts/`, `features/settings/`, `ui/App*.ets`) must depend only on `BackendPlugin` / `UnifiedInboxItem` / `UnifiedHostSummary`, never concrete backend stores or `'__<proto>__'` sentinels.
- Reuse shared seams instead of duplicating UI or state plumbing:
  - `HuksSecretVault` (`security/huks-secret-vault.ets`) + `secret-envelope.ts` for all HUKS-encrypted secrets (only `huks-secret-vault.ets` may import `@kit.UniversalKeystoreKit`)
  - `SerializedPreferencesStore` (`persistence/serialized-preferences.ets`) for serialized host/config stores
  - `TerminalStreamDriver` (`stream`/`splitStream`) for `TerminalPane` / `TerminalSurfaceView`
  - `TerminalOscObserver` for OSC `7501` (status), OSC `7577` (resume), and OSC `52` (clipboard)
  - `SingleFlightGenerationGuard` to drop stale async callbacks on host/pane switches
  - `UnifiedInboxItem` and `sortUnifiedInbox` / `filterUnifiedInbox` / `countUnifiedAttention` for unified Feed aggregation

## 5. Security, Privacy & Platform Floor

- Never persist SSH passwords or plaintext secrets to disk (use `HuksSecretVault` with explicit AAD prefixes and legacy-compatible envelope format).
- Enforce SSH host-key TOFU checks (`host_key_unknown` / `host_key_mismatch` hard stop).
- Request **no** new restricted ACL permissions (stay within the 7 standard permissions in `PRODUCT.md`).
- Keep `harmony/entry/libs/*.so`, signing material, machine-local paths, real IPs, and raw logs out of Git.

## 6. Required Regressions & Verification Gates

- Go tests (when `harmony/tailscale-go/` changes): `mise exec go@1.27.3 -- go test ./...`
- Static architecture boundary check (`harmony/scripts/architecture-boundary-regressions.mjs`, auto-run by `pnpm harmony:regression`) covering 8 rules: backend isolation (`herdr`, `tmux`, `ssh`), zero sentinel strings, single HUKS vault, terminal single-track, pure `ui/` & `notifications/`, keeping `state/ShellStore.ets` as the sole `*Store.ets` under `state/`, backend stores/services living under `backends/<proto>/`, and generic settings purity (`ShellStore` only, with Orca routes isolated in `app/OrcaRouteDispatcher.ets`).
- Protocol codec/parser, framing limits, attention sorting, and `UnifiedInbox` projection regression script in `harmony/scripts/<proto>-backend-regressions.mjs`, wired into `harmony/scripts/issue-regressions.mjs`.
- Repository gates (run in foreground):
  - `node harmony/i18n/generate-i18n.mjs --check`
  - `pnpm harmony:regression`
  - `pnpm harmony:check-boundary`
  - `pnpm check:changed`
  - `pnpm harmony:dev -- --build-only`
- Rebuild `liborca_tsnet.so` via `harmony/tailscale-go/build_ohos.sh` (verify TLS relocations `(none)` and exported symbols) when Go bridge exports change, then smoke-test on Phone portrait, Tablet split view, and floating window in light/dark modes.
