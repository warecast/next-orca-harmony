# PodPilot Code Management & PR/Issue Spec

## Contract Summary

- **Goal**: Decouple local Git source control from Orca (`SourceControlPort`) and add an independent, protocol-orthogonal Forge module (`CodeHostPort`, GitHub-first) so users can inspect diffs, PRs, CI checks, and Issues on HarmonyOS without requiring a paired Orca desktop host.
- **Context**: As of `v2026.12.8`, `SourceControlScreen.ets` supports `changes / history / compare`, but directly couples to `OrcaBackendStore`, `DirectTransport`, and `backends/orca/services/workspace-tools-service.ets`. It has no PR/Issue views and cannot serve Herdr, tmux, SSH, or Rex workspaces.
- **Source of truth**: [PRODUCT.md](../../PRODUCT.md) · [DESIGN.md](../../DESIGN.md) · `harmony/scripts/architecture-boundary-regressions.mjs` (Rule 9).

## Two-Layer Decoupled Architecture

1. **Layer A — `SourceControlPort` (Host Workspace Git, `backends/core/source-control-port.ts`)**:
   - Canonical Git snapshot types (`GitChangeEntry`, `GitStatusSnapshot`, `GitHistoryCommitItem`, `GitHistoryPage`, `GitComparedFileEntry`, `GitCommitCompareSnapshot`, `GitBranchCompareSnapshot`).
   - Explicit `SourceControlCapabilities` (`canStage`, `canCommit`, `canSync`, `canCompare`, `canHistory`).
   - **Orca adapter** (`backends/orca/orca-source-control-adapter.ets`): wraps `workspace-tools-service.ets` with full capabilities (zero regression for existing Orca users).
   - **Non-Orca adapter** (`T1-W2`, planned): `backends/core/ssh-source-control-adapter.ets` over shared Go SSH bridge / Herdr `machine.exec` with read-only-first allowlisted `git` commands (`--porcelain=v2`, `diff`, `log`, `remote get-url origin`).
2. **Layer B — `CodeHostPort` (Hosted Forge PR/Issue, `T1-W3`/`T1-W4`, planned)**:
   - Orthogonal to terminal protocols; GitHub REST API (plus Enterprise base URL) first, extensible to GitLab/Gitea.
   - **Default auth (desktop-free)**: Fine-grained PAT stored exclusively in `HuksSecretVault` (independent alias `podpilot.codehost.tokens.v1` + explicit AAD prefix).
   - **Optional fallback (`T1-W4`)**: host-side `gh pr/issue --json` over paired SSH/Herdr (zero tokens on phone).
   - **Opt-in & Invisible**: hidden until configured; when active, surfaces linked PR badge/checks inside `SourceControlScreen` via `loadRemoteOriginUrl()` + current branch, and supports one-tap "Hand off to Agent" prompt routing to Orca/Herdr/Rex/tmux.

## Statechart

```mermaid
flowchart TD
  ENTRY(["Open Source Control / Code"]) --> FORGE{"Forge configured?\n(PAT or SSH gh)"}
  FORGE -->|"No"| LOCAL["Local Git via SourceControlPort\n+ optional setup hint"]
  FORGE -->|"Yes"| FETCH["SingleFlight fetch\nPR / Issue / Checks"]
  FETCH -->|"Rapid tap / repo switch"| DROP["Drop stale generation callback"]
  FETCH -->|"401 / 403 token expired"| REAUTH["Prompt token refresh\n(Keep cached read-only list)"]
  FETCH -->|"Timeout / offline"| OFFLINE["Keep cached view + retry bar"]
  FETCH -->|"OK"| DETAIL["PR / Issue detail\n(Diff / CI / Comments)"]
  DETAIL -->|"Comment / Review / Merge"| CONFIRM{"High-risk write?\n(Merge / Close)"}
  CONFIRM -->|"Cancel"| DETAIL
  CONFIRM -->|"Confirm"| SUBMIT["Idempotent submit + refresh"]
  DETAIL -->|"Hand off to Agent"| HANDOFF["Build prompt draft\nroute to Orca/Herdr/Rex"]
  HANDOFF -->|"Cancel"| DETAIL
```

## Invariants & Falsifiable Checks

1. **Zero Orca Regression**: Orca `changes / history / compare` behavior remains identical through `OrcaSourceControlAdapter`.
   - _Check_: `harmony/scripts/source-control-regressions.mjs` + `pnpm harmony:dev -- --build-only`.
2. **Source Control & Code Host Purity (Rule 9)**: `features/source-control/` and `features/code-host/` must never import `backends/orca/`, `transport/direct-transport`, or `mobile/orca-mobile`.
   - _Check_: `harmony/scripts/architecture-boundary-regressions.mjs` (Rule 9 + negative self-test).
3. **Single HUKS Vault & Zero Secret Leakage**: Forge PATs use only `HuksSecretVault`; diagnostic logs/exports redact `ghp_`, `github_pat_`, and `Authorization` headers.
   - _Check_: Rule 3 (single HUKS vault) + pure-TS token redaction tests in `T1-W3`.
4. **SSH Git Injection Safety (`T1-W2`)**: every ref/path validated via `isSafeGitRef` and shell-escaped, rejecting `-`-prefixed argument injection.
   - _Check_: injection fixture tests in `source-control-regressions.mjs` (`T1-W2`).

## Rollout Waves

| Wave      | Scope                                                                                                                                                                      | Status                  |
| --------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------- |
| **T1-W1** | `SourceControlPort`, `OrcaSourceControlAdapter`, decouple `SourceControlScreen` / Compare / History views, enforce Rule 9, add `source-control-regressions.mjs`            | **Done (`338bb515f1`)** |
| **T1-W2** | `HerdrSourceControlAdapter` + `git-cli-parser.ts` (read-only Git for Herdr via `machine.exec`) + command injection regressions                                             | **Done (`5875921545`)** |
| **T1-W3** | `CodeHost` module (`code-host-types.ts`, `github-rest-parsers.ts`, HUKS PAT vault, GitHub REST client, `CodeHostStore`, PR/Issue UI, CI Checks, Diff reuse, branch PR bar) | **Done**                |
| **T1-W4** | Cross-protocol "Hand off Issue/PR to Agent" + optional `SshGhProvider` host fallback                                                                                       | Planned                 |
