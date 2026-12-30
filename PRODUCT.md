# PodPilot Product Contract

`PodPilot — Remote Terminal & Agent Manager`（远程终端与智能体管理）：solo/indie multi-protocol HarmonyOS NEXT client for local-first remote terminals and AI agents (`warecast/next-orca-harmony`; built-in Orca, Herdr, and tmux backends with extensible protocol registry for Rex and future protocols).

## Origin & Small Core

- Solves a concrete personal need: reviewing live agent status, approving prompts, inspecting diffs, and reaching remote terminals across multiple hosts and protocols on HarmonyOS phones, tablets, and foldables away from the desk.
- **First-Class Core**:
  1. Multi-form-factor native HarmonyOS UI (Phone, Tablet split view, Foldable / Floating window, light/dark modes).
  2. Multi-path encrypted transport (LAN direct, embedded `liborca_tsnet.so`, SSH/`tsnet` bridge, encrypted relay, offline queue).
  3. Pluggable protocol layer (`BackendRegistry` + `BackendCapabilities`): built-in `Orca`, `Herdr`, and `tmux` (`tmux -C` control mode) backends, extensible via `OSC 7501`/`OSC 52` to `Rex` and future protocols without duplicating UI shells.
  4. Native OS integrations (`FormKit`, `LiveViewKit`, `PushKit`, `CoreSpeechKit`, `UserAuthenticationKit`, `ScanKit`, `AppLinkingKit`).
- **Brand Policy**:
  - **Pod** = 群组、独立舱体 → independent terminals, agents, and work sessions (also retains the whale-pod heritage from early Orca support).
  - **Pilot** = 驾驶员、领航员 → remote control, management, and scheduling across hosts.
  - Official subtitle: `Remote Terminal & Agent Manager` / `远程终端与智能体管理` (disambiguates PodPilot from Kubernetes Pod).
  - Retain neutral product name `PodPilot` and bundle ID `io.github.warecast.nextorca` across multi-protocol releases (avoiding upstream trademark conflicts and ICP/copyright re-filing).
- **Explicit Non-Goals**:
  - No embedded local shell execution or public LLM inference service on device.
  - No central user account system or default telemetry (`diagnostics` is strictly opt-in).
  - No paywall or commercial feature gate on local-first core workflows.

## Permissions & Privacy Floor

- Strictly limited to 7 standard permissions: `INTERNET`, `GET_NETWORK_INFO`, `VIBRATE`, `ACCESS_BIOMETRIC`, `PRIVACY_WINDOW`, `DETECT_GESTURE`, `MICROPHONE`.
- Clipboard reads use temporary `PasteButton` authorization.
- Public open-source code excludes `PodPilot` trademark, icons, and store assets (see `TRADEMARK.md`, `NOTICE`).

## Solo + Agents Operating Model & Release Cadence

- Maintained by `1 human + Agents` with community contributions; recurring ops automation (upstream tracking, triage, AGC copy drafts) lives in the private local `podpilot-ops` repo.
- **Dual-track cadence (`Asia/Shanghai`)**:
  - AppTest beta: at most 1 build/day, weekday `10:30–14:30` window.
  - AppGallery release: weekly Wednesday `09:30–11:30` **Promote-only** from a Monday `14:30`-cutoff beta RC soaked >= 24h in AppTest (hotfix only for P0).
- **Sustainability**: purely voluntary donations (`SPONSOR.md`: Afdian / WeChat Tip QR) with no paid feature unlocks or SLA. Any future optional hosted service (e.g. relay/push gateway) stays strictly opt-in and non-essential for self-hosters.

## Current Milestones & Focus (2027)

- Native concurrency & memory smoothness under multi-host, high-session workloads.
- Weak-network/offline seamless recovery across LAN, `tsnet`, and relay.
- LiveView formal entitlement approval and `App Linking` (`podpilot.cn`) activation.
