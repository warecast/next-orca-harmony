# PodPilot Design Principles

## Core vs. Adapter Architecture

- **Durable Substrate (`ui/`, `liveview/`, `formability/`, `notifications/`, `platform/`)** must depend on narrow domain interfaces (`Host`, `Session`, `Approval`, `Terminal`, `Feed`, `UnifiedInboxItem`, `TerminalStreamDriver`) and capability flags, never backend-specific wire fields.
- **Pluggable Backend Seam (`harmony/entry/src/main/ets/backends/core/`)**:
  - `backend-types.ts` & `backend-registry.ts` define `BackendKind`, `BackendCapabilities`, and `BackendRegistry` so `orca`, `herdr`, `tmux`, and future protocols share one capability-driven shell.
  - Shared SSH transport (`harmony/tailscale-go/ssh_bridge.go`, `ssh-native-bridge.ets`, `ssh-host-config.ts`) centralizes Ed25519 keygen, TOFU host-key verification, `direct`/`tailscale` dialing, keepalive, and loopback WebSocket auth across SSH-based modes (`herdr`, `tmux` `-C` control mode, and reserved `pty`/future modes), paired with `TerminalOscObserver` (OSC `7501`/`7577`/`52`) as the shared terminal status substrate.
- **Upstream Orca Protocol Boundary** is isolated inside `harmony/mobile-adapter/`, `harmony/entry/src/main/ets/protocol/`, and `harmony/entry/src/main/ets/transport/` (anchored by `AdapterRpcClient` in `rpc-client-port-adapter.ets`). Non-Orca backends under `backends/` must never import `mobile/orca-mobile` or `transport/direct-transport`.
- **New Protocol Admission Gate**: every new protocol requires a read-only protocol spike (transport, auth, state stream, terminal framing, license boundary) before adding production code; follow [harmony/docs/protocol-admission-checklist.md](harmony/docs/protocol-admission-checklist.md).
- When a proposed feature is a volatile surface experiment rather than durable protocol/UX substrate, default to **Defer** instead of expanding core.

## Trade-off Priorities

- **Local-First > Cloud Convenience**: never add a hosted service for capabilities that can run directly between client and user host daemon.
- **Opt-in & Invisible**: experimental, high-protocol-version, or optional cloud/push features stay invisible and zero-traffic when unconfigured or unsupported by the paired desktop host.
- **Native Reliability > Feature Count**: prioritize multi-form-factor layout stability, reconnection determinism, and low memory overhead over chasing upstream tab proliferation.
- **Public Boundary > Automation Convenience**: keep ops prompts, signing keys, legal source files, and store screenshots outside the public repo.

## Testing & Verification Policy

- Commit automated regression gates in `harmony/scripts/` only for costly silent failures: protocol codecs, parsers, ArkWeb sandbox/security boundaries, persistence/migrations, layout budgets, and concurrency/state races.
- Validate UI changes across Phone portrait, Tablet landscape split view, and floating window resizing in both light and dark modes.
