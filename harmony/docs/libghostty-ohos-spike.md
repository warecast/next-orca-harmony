# `libghostty-ohos` Spike Report (T2-W0)

Date: 2026-12-31
Branch: `spike/libghostty-ohos`
Package: `libghostty-ohos@0.1.1` (OHPM: `https://ohpm.openharmony.cn/ohpm/libghostty-ohos`)
License: **MIT** (`Copyright (c) 2026 wiedymi`) — compatible with PodPilot Apache-2.0 (`harmony/`). Add MIT attribution to `NOTICE` before enabling in production builds.

## 1. G1 — Build, OHPM, Boundary & Privacy Audit

### 1.1 OHPM & SDK Compatibility

- `ohpm install` succeeded cleanly against `compatibleSdkVersion: '6.0.0(20)'`.
- Package `module.json`: `minAPIVersion: 12`, `targetAPIVersion: 20`, `compileSdkVersion: "6.0.0.47"`, `deviceTypes: ["default", "2in1"]`.
- Bundled native binaries & assets (`oh_modules/libghostty-ohos/`):
  - `libs/arm64-v8a/liblibghostty_ohos.so` (1.92 MB, **included** in HAP)
  - `libs/arm64-v8a/libc++_shared.so` (1.26 MB, **included** in HAP)
  - `prebuilt/arm64-v8a/libghostty_vt.a` (14 MB static archive, **excluded** from HAP by hvigor)
  - `src/main/resources/rawfile/fonts` (2.4 MB, includes `SymbolsNerdFontMono-Regular.ttf` 2.51 MB, **included** in HAP)
  - `src/main/resources/rawfile/themes` (1.8 MB)
  - Measured `entry-default-signed.hap` size: **45 MB** (`hvigorw assembleHap` succeeded in 45.3s; `compatibleSdkVersion: 6.0.0(20)`).
- `pnpm harmony:check-boundary`: **PASS** (dependencies remain in gitignored `oh_modules/`; no `.so` committed to Git).
- `architecture-boundary-regressions.mjs`: `GhosttyTerminalSurfaceView.ets` added to `TERMINAL_SINGLE_TRACK_FILES` (Rule 4: zero `direct-transport` or `customStream` coupling).

### 1.2 Privacy / AppGallery Finding (`pasteboard`) — **RESOLVED in wrapper**

- Upstream `oh_modules/libghostty-ohos/src/main/ets/TerminalSurface.ets` (lines 3, 370, 391, 393, 397) calls:
  - `pasteboard.getSystemPasteboard().hasDataSync()`
  - `pasteboard.getSystemPasteboard().getDataSync()`
    inside its `ResponseType.RightClick` context menu without using HarmonyOS `PasteButton` temporary authorization.
- **Impact**: `PRODUCT.md` restricts clipboard reads to temporary `PasteButton` authorization, and AppGallery review can reject silent/direct `getDataSync()` reads.
- **Implemented Remediation**: `GhosttyTerminalSurfaceView.ets` now **bypasses** upstream `TerminalSurface.ets` completely and mounts `XComponent({ libraryname: 'libghostty_ohos' })` directly with `TerminalController` (zero `pasteboard` imports/reads). Clipboard pastes continue through PodPilot's existing `PasteButton`-compliant `TerminalKeyDock`. Enforced by `harmony/scripts/terminal-renderer-engine-regressions.mjs`.

## 2. API Surface vs. ArkWeb (`TerminalSurfaceView.ets`) Gaps

| Capability                        | ArkWeb (`terminal.html`)                                                                               | `libghostty-ohos@0.1.1`                                                      | Impact / Notes                                                       |
| --------------------------------- | ------------------------------------------------------------------------------------------------------ | ---------------------------------------------------------------------------- | -------------------------------------------------------------------- |
| Terminal stream I/O               | `TerminalStreamDriver`                                                                                 | `TerminalController.feed(str)` / `setInputListener(cb)`                      | Wired cleanly through `TerminalStreamDriver`                         |
| Resize / cols & rows              | `onSubscriber(id, cols, rows)`                                                                         | `setSizeListener((size) => ...)`                                             | Wired to `stream.fit()`                                              |
| Theme colors                      | Full 16-color + contrast                                                                               | `updateConfig({ bgColor, fgColor })` (ARGB) + bundled theme names            | Custom 16-color host palettes not yet pushed to `TerminalController` |
| Font family / lineHeight / weight | Full CSS/xterm options                                                                                 | `fontSize` only                                                              | Gap for custom typography preferences                                |
| Predictive echo overlay           | `predictive-echo.js`                                                                                   | Not available                                                                | Evaluate native latency on device first                              |
| Terminal modes callback           | `altScreen`, `mouseTrackingMode`, `kittyKeyboardFlags`, `applicationCursorKeysMode`, `modifyOtherKeys` | Not exposed in `TerminalController`                                          | Affects smart key dock mode-aware encoding                           |
| Scroll state callback             | `onScrollStateChange(atBottom, hasUnread)`                                                             | Not exposed (`resetScroll()` / `getScrollbackSize()` only)                   | Floating scroll-to-bottom indicator stays hidden                     |
| Select all                        | Supported                                                                                              | Not exposed                                                                  | No-op in Spike `TerminalSurfaceActions`                              |
| Clear buffer                      | `clearBuffer()`                                                                                        | Not exposed                                                                  | Spike feeds `\x1b[2J\x1b[3J\x1b[H`                                   |
| Link activation                   | `onOpenLink`                                                                                           | `onLinkActivated` (note: 16ms `setInterval` polling in `TerminalController`) | Check idle battery impact on device                                  |

## 3. Dual-Engine Opt-in Architecture

- Setting: `terminalRendererEngine: 'arkweb' | 'ghostty'` (default: `'arkweb'`, persisted in `orca-harmony-terminal-prefs` via `SerializedPreferencesStore`).
- Automatic fallback: if `controller.isRendererReady()` is `false` on attach, `GhosttyTerminalSurfaceView` invokes `onFallbackToArkWeb(reason)` and `TerminalPane` transparently renders `TerminalSurfaceView` (ArkWeb).

## 4. Real-Device Verification Matrix (G2–G7)

> Automated on-device pass executed 2026-12-31 on `DAL-W20` (`HarmonyOS 7.0.0.130`, `3036x1952`, full-screen tablet mode) using in-place `hdc install -r` (commit `6a41ddbc80`). Note: live interactive session checks (real typing, TUI stress, Bluetooth keyboard, multi-session replay benchmark) were intentionally skipped during automated read-only QA to avoid touching user hosts/data.

| ID  | Check                                | Pass Criteria                                                                                   | Status                                                                                                                                                                     |
| --- | ------------------------------------ | ----------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| G1  | Build + boundary + license + privacy | `assembleHap` passes on `6.0.0(20)`; boundary passes; MIT compatible; `pasteboard` issue logged | **DONE** (`pasteboard` bypass implemented in `6a41ddbc80`; 0 `pasteboard`/`READ_PASTEBOARD` hits in 8,586 `hilog` lines on device)                                         |
| G2  | Chinese IME composition              | Pinyin pre-edit, commit, backspace, enter without dup/drop/garble                               | Pending manual QA                                                                                                                                                          |
| G3  | Full-screen TUI high refresh         | Claude Code / Codex / `vim` / `htop` smooth scroll, no corruption/crash                         | Pending manual QA                                                                                                                                                          |
| G4  | Multi-form-factor resize reflow      | Phone portrait/landscape, Tablet split, floating window drag                                    | Partial (tablet full `3036x1952` smoke & responsive pass; `TerminalSettings` Opt-in toggle renders cleanly & toggles `0 -> 1 -> 0` with 0 crashes; floating/phone pending) |
| G5  | Selection, copy, `TerminalKeyDock`   | Long-press copy, Ctrl/Esc/Arrow/Tab keys, `PasteButton` paste                                   | Pending manual QA                                                                                                                                                          |
| G6  | Hardware keyboard (`2in1` prep)      | Bluetooth keyboard `Ctrl+C/D/Z/L`, arrows, modifiers pass through                               | Pending manual QA                                                                                                                                                          |
| G7  | Perf benchmark vs ArkWeb             | Same device & replay trace: cold/warm first frame + 1 & 4 session memory footprint              | Pending manual QA (idle launch baseline on `DAL-W20`: `Total PSS 401,838 KB`, `Private Dirty 17,828 KB`, `Heap Alloc 178,326 KB`)                                          |

## 5. Recommendation

- **Do NOT promote `libghostty-ohos@0.1.1` as default yet.** Keep it strictly behind the `Opt-in` experimental toggle until:
  1. ~~`TerminalSurface`'s direct `pasteboard.getDataSync()` call is replaced with a `PasteButton`-compliant wrapper~~ — **Resolved in `6a41ddbc80`** (direct `XComponent` + `TerminalController` wrapper with regression guard);
  2. Terminal modes (`altScreen`, `applicationCursorKeysMode`, `kittyKeyboardFlags`, `bracketedPasteMode`) and scroll state are evaluated/bridged;
  3. G2–G7 live interactive device benchmarks (including `GhosttyTerminalSurfaceView` mounted on a real/demo session) demonstrate clear memory/latency wins over ArkWeb.
