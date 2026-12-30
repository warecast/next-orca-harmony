# Security Policy

## Reporting a Vulnerability

**Please do not report exploitable security vulnerabilities through public GitHub issues, pull requests, or discussions.**

Report them privately through GitHub Security Advisories for this repository:
[**Security -> Report a vulnerability**](https://github.com/warecast/next-orca-harmony/security/advisories/new).
Only you and the repository maintainers can see the report.

If the vulnerability affects upstream Orca desktop/mobile core (`stablyai/orca`) rather than PodPilot's HarmonyOS client or HMS push gateway, please also coordinate with upstream Orca via `https://github.com/stablyai/orca/security/advisories/new`.

### What to Include

- The affected component (`harmony/` client, embedded `liborca_tsnet.so` bridge, ArkWeb preview/terminal/visuals, deep links / `Want` / FormKit / Push Kit routing, or `cloud/apps/push` HMS relay)
- The exact PodPilot version (`versionName` / `versionCode`) or commit hash on `main`, and HarmonyOS API/device details
- A minimal, reproducible proof-of-concept verified against the latest release or `main`
- The trust boundary crossed: attacker starting position and gained capability

## Threat Model & Scope

PodPilot is a local-first multi-protocol HarmonyOS client that connects to user-authorized remote hosts (Orca, Herdr, tmux, and extensible backends) over direct LAN, SSH, embedded userspace Tailscale (`liborca_tsnet.so`), or end-to-end encrypted relay channels.

### In Scope

- **Credential & local storage boundary leaks**: paired host tokens or SSH device keys (HUKS-encrypted), host-key TOFU pins, relay resume tokens, or embedded Tailscale keys leaking to another app, backup target, log export, or untrusted remote party
- **IPC / Ability / Deep link / Push boundary bypasses**: an external app, malicious deep link, crafted `Want`, or untrusted push payload executing remote agent/terminal inputs or privileged actions without user confirmation
- **WebView sandbox escapes**: terminal, Markdown, visual card, file preview, or in-app browser WebViews reading arbitrary app sandbox files or bypassing network/protocol restrictions
- **Push gateway abuse or bypass**: unauthorized cross-host device deletion, quota bypass, or unauthenticated access on `cloud/apps/push`

### Out of Scope

- Issues requiring root/unlocked-device physical access where the attacker already owns the OS user session without biometric lock enabled
- Vulnerabilities exclusively inside third-party desktop AI CLIs, user-managed desktop hosts, or upstream dependencies unless PodPilot's integration weakens their guarantees
- Theoretical or source-only hardening suggestions with no exploitable trust-boundary crossing (please open a regular public issue or PR for those)

## Disclosure & Updates

- Confirmed security fixes land on `main` and ship in the next GitHub Release and AppGallery update.
- Please allow a reasonable remediation window before public disclosure of exploit details.
