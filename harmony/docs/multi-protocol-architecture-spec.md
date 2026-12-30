# PodPilot Multi-Protocol Architecture Refactor Spec

## Contract Summary

- **Goal**: Refactor `harmony/` into a protocol-agnostic, durable substrate where **Orca** is a pluggable backend peer alongside **Herdr**, **tmux**, and future protocols (e.g., Rex, plain SSH). Eliminate shell-layer protocol hardcoding, sentinel routing hacks, duplicated HUKS/SSH host stores, dual-track terminal drivers, and internal `ui/Orca*` naming debt.
- **Context**: As of `8a1a621c7a` (`2026-12-30`), PodPilot supports Orca, Herdr, and tmux (`-C`), has a shared Go SSH bridge (`sshModeHandler`), a static `BackendRegistry` descriptor table, and `TerminalOscObserver` (`OSC 7501`/`7577`/`52`). However, `AppStore.ets` (3,592 lines), `FeedStore.ets` (2,031 lines), and 18+ shell/navigation files still couple directly to `orca-mobile` (134 imports) and `herdrStore`/`tmuxStore` singletons, with 3 duplicate HUKS stores, `__herdr__`/`__tmux__` sentinel `worktreeId` routes, and `TerminalPane.ets` importing `DirectTransport` directly.
- **Repos in scope**: `warecast/next-orca-harmony` (`harmony/` and `DESIGN.md` only).
- **Source of truth**:
  - Product contract: [PRODUCT.md](../../PRODUCT.md)
  - Design principles: [DESIGN.md](../../DESIGN.md)
  - New protocol gate: [protocol-admission-checklist.md](protocol-admission-checklist.md)
  - Automated architecture boundary gate (landed in Wave 5): `harmony/scripts/architecture-boundary-regressions.mjs`
- **Non-goals**:
  - Do not modify upstream baseline directories (`src/`, `mobile/`, `cloud/`, root `package.json`).
  - Do not rewrite `harmony/mobile-adapter/` upstream synchronization internals; encapsulate Orca behind `backends/orca/`.
  - Do not rename HarmonyOS system Ability compatibility names (`OrcaFormAbility`, `OrcaLiveViewCardAbility`, `OrcaInsightIntentExecutor`, `OrcaWidgetCard`, `OrcaQuickLaunchCard`), `module.json5` registrations, or bundle ID `io.github.warecast.nextorca`.
  - Do not add restricted ACL permissions beyond the 7 standard permissions in `PRODUCT.md`.
  - Do not implement production drivers for new protocols (e.g., Rex) during this refactor.
- **Constraints**:
  - **Backward compatibility**: Preserve existing Preferences store names (`orca-harmony-hosts`, `podpilot-herdr-hosts`, `podpilot_tmux_hosts`), HUKS key aliases (`orca.harmony.host-secrets.v1`, `podpilot.herdr.host-secrets.v1`, `podpilot.tmux.host-secrets.v1`), AAD prefixes, and AES-256-GCM payload envelopes byte-for-byte.
  - **Strict ArkTS / ArkUI V2**: No `any`/`unknown` or untyped literals; keep pure `.ts` modules free of `@kit.*` imports so Node `tsx` regression suites import them directly.
  - **Public boundary**: Never stage signing materials, `.so` binaries, `oh_modules`, machine-local paths, or real host data.
- **Done when**:
  - All 6 Waves (Wave 0–5) are committed on `refactor/multi-protocol-architecture`.
  - Core shell & substrate layers (`ui/`, `state/ShellStore.ets`, `application/unified-inbox.ts`, `application/multi-backend-widget-summary.ts`, `navigation/Routes.ets`, `notifications/notification-route.ets`, `pages/Index.ets`, `features/home/HomeScreen.ets`, `features/home/DeviceSidebar.ets`, `features/hosts/DevicesTabView.ets`, `features/hosts/MeTabView.ets`, `features/settings/ProtocolsSettings.ets`, `features/settings/SettingsMenuSections.ets`, `features/ssh/*`) have **0** direct imports of `herdr-session-store`, `tmux-session-store`, or `orca-mobile`.
  - Full-repo count of `'__herdr__'` / `'__tmux__'` sentinel strings is **0**.
  - Only `security/huks-secret-vault.ets` imports `@kit.UniversalKeystoreKit`.
  - `features/terminal/TerminalPane.ets` and `application/terminal-surface-controller.ets` have **0** imports of `transport/direct-transport`.
  - `state/AppStore.ets` and `ui/Orca*.ets` are retired (migrated to `ShellStore` + `OrcaBackendStore` and `ui/App*.ets`).
  - `harmony/scripts/architecture-boundary-regressions.mjs` passes with 0 violations (and negative self-tests prove each rule fails on injected violation).
  - Full verification gates pass at the end of every Wave.
- **GitHub Issue / Project Links**: Tracking on branch `refactor/multi-protocol-architecture` (no external issue created in this local refactor wave).

## Target Architecture

```mermaid
flowchart TD
  UI["Shell UI & Shared SSH Views\nIndex / Home / Devices / Feed / SshShell"] --> SHELL["Headless Shell State\nShellStore + AppTheme / AppPrimitives"]
  OS["OS Compat Abilities\nFormAbility / LiveView / Intent"] --> SHELL
  SHELL --> REG["Runtime Registry & Ports\nBackendRuntimeRegistry + BackendPlugin"]
  UI --> TERM["Single-Track Terminal\nTerminalPane + TerminalStreamDriver"]
  REG --> ORCA["backends/orca\nOrcaBackendPlugin + OrcaBackendStore"]
  REG --> HERDR["backends/herdr\nHerdrBackendPlugin"]
  REG --> TMUX["backends/tmux\nTmuxBackendPlugin"]
  REG --> NEXT["Future Protocols\n(Zero shell edits)"]
  ORCA --> ADAPT["mobile-adapter\n(Upstream Orca seam)"]
  ORCA --> VAULT["Shared Vault & Prefs\nHuksSecretVault + SerializedPreferences"]
  HERDR --> SSHBASE["Shared SSH Substrate\nSshHostStore + SshSessionBase + Go Bridge"]
  TMUX --> SSHBASE
  SSHBASE --> VAULT
  SSHBASE --> OSC["TerminalOscObserver\nOSC 7501 / 7577 / 52"]
  ORCA --> TERM
  HERDR --> TERM
  TMUX --> TERM
```

## Cross-Protocol Lifecycle Statechart

```mermaid
flowchart TD
  START(["User Tap / Card / Notification"]) --> RESOLVE["BackendRuntimeRegistry\nLookup by backendKind"]
  RESOLVE -->|"Missing / Disabled"| FALLBACK["Fallback to list + banner\n(No crash)"]
  RESOLVE -->|"Pair / Edit"| PAIR["SshPair / OrcaPair\nTOFU host-key check"]
  PAIR -->|"Cancel / Reject"| IDLE(["Unsaved return"])
  PAIR -->|"Trusted & Saved"| READY["Host Ready\nHuksSecretVault persisted"]
  RESOLVE -->|"Open Terminal / Session"| OPEN["SingleFlightGenerationGuard\ngen++"]
  OPEN -->|"Rapid double-tap"| DROP["Drop stale gen callbacks"]
  OPEN -->|"Connected"| LIVE["TerminalStreamDriver\nlive stream + OSC observer"]
  LIVE -->|"Timeout / Disconnect"| RECON["Exponential backoff\n(Keep current view)"]
  RECON -->|"Manual Disconnect / Cancel"| ENDED(["ended (stop retry)"])
  RECON -->|"Network Restored"| LIVE
  LIVE -->|"Resume / Notification Reopen"| RESUME["Reuse same target\nor bump generation"]
  RESUME --> OPEN
```

## Invariants & Falsifiable Checks

1. **Zero Data / Key Loss on Upgrade**: Existing Preferences names, HUKS aliases, AAD prefixes, and AES-256-GCM envelope format remain identical.
   - _Falsifiable check_: Pure round-trip codec test in `harmony/scripts/` + constant assertions on the 3 legacy aliases/store names.
2. **Synthetic 4th Protocol Requires Zero Core Edits**: Registering `mock-proto` in `BackendRuntimeRegistry` participates automatically in host aggregation, `UnifiedInbox` sorting/filtering, `mergeMultiBackendWidgetSummary`, `NotificationRoute`, and `ProtocolRouteCommand`.
   - _Falsifiable check_: End-to-end synthetic `mock-proto` assertions in `harmony/scripts/backend-registry-regressions.mjs`.
3. **Unidirectional Dependency Enforcement**: Non-Orca backends, core substrate, and shell views obey strict import boundaries; zero `__herdr__`/`__tmux__` sentinels.
   - _Falsifiable check_: `harmony/scripts/architecture-boundary-regressions.mjs` with negative tests proving violations exit non-zero.
4. **Single-Track Terminal & Generation Safety**: Orca, Herdr, and tmux all flow through `TerminalStreamDriver`; stale concurrent `open()` callbacks are dropped.
   - _Falsifiable check_: Interleaved generation guard regression test + static import ban on `DirectTransport` inside `TerminalPane.ets` / `terminal-surface-controller.ets`.
5. **OS Compatibility & Public Boundary**: `OrcaFormAbility`, `OrcaLiveViewCardAbility`, `OrcaInsightIntentExecutor`, `module.json5`, bundle ID, and 7 standard permissions remain unchanged; `src/`, `mobile/`, `cloud/` stay untouched.
   - _Falsifiable check_: `pnpm harmony:check-boundary`, `git diff --name-only 8a1a621c7a..HEAD`, and `pnpm harmony:dev -- --build-only`.

## Target Metrics & Verification Commands

| Metric                                                                           | Baseline (`8a1a621c7a`) | Target (Wave 5) |
| -------------------------------------------------------------------------------- | ----------------------: | --------------: |
| Core shell files directly referencing `herdrStore`/`tmuxStore`                   |               18+ files |               0 |
| `__herdr__` / `__tmux__` sentinel occurrences in `ets/`                          |                       6 |               0 |
| Files importing `@kit.UniversalKeystoreKit` (`huks`)                             |                       3 |               1 |
| `ui/Orca*.ets` internal files                                                    |         8 (379 imports) |               0 |
| `state/AppStore.ets` lines                                                       |                   3,592 |     0 (deleted) |
| `TerminalPane.ets` / `terminal-surface-controller.ets` `DirectTransport` imports |                       2 |               0 |

Repeatable verification gate (run in foreground inside worktree at the end of every Wave):

```sh
timeout 900 pnpm harmony:regression \
  && timeout 900 pnpm harmony:check-boundary \
  && node harmony/i18n/generate-i18n.mjs --check \
  && timeout 900 pnpm check:changed \
  && timeout 900 pnpm harmony:dev -- --build-only
```

## Rollout Waves

| Wave   | Scope                                                                                                                      | Exit Commit Summary                                                                                |
| ------ | -------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------- |
| Wave 0 | Isolated worktree, durable Spec, close `backends/tmux/` isolation gap                                                      | `docs(harmony): add multi-protocol architecture refactor spec and close tmux isolation gate`       |
| Wave 1 | `HuksSecretVault`, `SerializedPreferencesStore`, `SshHostStore`, `SshSessionStoreBase`, `OrcaTerminalStreamDriver`         | `refactor(harmony): unify HUKS vault, SSH host/session substrate, and TerminalStreamDriver`        |
| Wave 2 | `BackendPlugin` + `BackendRuntimeRegistry`, zero-dependency `unified-inbox.ts`, zero sentinel routes/widgets/notifications | `refactor(harmony): add runtime BackendPlugin registry and eliminate protocol sentinel routes`     |
| Wave 3 | Split `AppStore.ets` into `ShellStore.ets` + `backends/orca/orca-backend-store.ets` + `bootstrap-backends.ets`             | `refactor(harmony): split AppStore into protocol-agnostic ShellStore and OrcaBackendStore`         |
| Wave 4 | Decouple shell views onto `ShellStore` + `BackendRuntimeRegistry`; consolidate `SshPairScreen` & `SshTerminalScreen`       | `refactor(harmony): decouple shell views onto BackendRegistry and unify SSH pair/terminal screens` |
| Wave 5 | Rename `ui/Orca*.ets` → `ui/App*.ets`, decouple `StatusViews.ets`, add `architecture-boundary-regressions.mjs`, sync docs  | `refactor(harmony): rename ui/Orca* to App*, enforce architecture boundary gate, and update docs`  |

## Stop Budget & Rollback Condition

- **Stop budget**: If any single Wave hits 2 consecutive unresolved ArkTS compiler, ArkUI V2 reactivity, or regression failures, stop and escalate with evidence rather than pushing across Waves.
- **Rollback condition**: Because each Wave lands as an independent, green commit while preserving all persisted store names, HUKS key aliases, and OS Ability names, any Wave can be reverted independently with `git revert <commit>` without losing user data.
