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

## 3. Dual-Engine Opt-in Architecture & T2-W1 UX Parity

- Setting: `terminalRendererEngine: 'arkweb' | 'ghostty'` (default: `'arkweb'`, persisted in `orca-harmony-terminal-prefs` via `SerializedPreferencesStore`).
- Automatic fallback: if `controller.isRendererReady()` is `false` on attach, `GhosttyTerminalSurfaceView` invokes `onFallbackToArkWeb(reason)` and `TerminalPane` transparently renders `TerminalSurfaceView` (ArkWeb).
- **T2-W1 UX parity improvements** (verified on `DAL-W20` with `0` `THREAD_BLOCK` / `JS_ERROR` / `CPP_CRASH` / `pasteboard` reads):
  1. **16-color bundled theme mapping** (`resolveGhosttyThemeName`): maps all 10 `TerminalColorThemeId` presets to bundled `libghostty-ohos` themes (`Aizen_Dark`/`Aizen_Light`, `TokyoNight`, `Catppuccin_Mocha`/`Catppuccin_Latte`, `Dracula`, `Nord`, `Gruvbox_Dark`, `iTerm2_Solarized_Light`), applied inside the deferred post-`onLoad` tick.
  2. **Output coalescing**: routes `onOutput(chunk, onParsed)` through PodPilot's `TerminalWriteCoalescer` and triggers `markInteractive()` on input.
  3. **Incremental ANSI mode tracking** (`TerminalOutputModeTracker`): parses split-chunk DEC private modes (`?1`, `?47`/`?1047`/`?1049`, `?9`/`?1000`/`?1002`/`?1003`, `?2004`), Kitty keyboard push/pop/set, `modifyOtherKeys`, and `ESC c` reset, wiring `onModesChange` into `TerminalPane`'s `encodeTerminalKeyForModes` smart key dock.
  4. **Selection & write-only copy bar**: implements `selectAll` / `cancelSelect`, checks native selection on touch-up (60ms debounce), shows a floating `Copy` / `Cancel` capsule (`BlurStyle.COMPONENT_THICK`), and writes clipboard strictly via `pasteboard.getSystemPasteboard().setData(...)` (zero clipboard reads).
  5. **Passive scroll-to-bottom & clean focus handoff**: downward drag outside `altScreen` surfaces the scroll-to-bottom pill and marks unread output; short tap routes to `onKeyboard()` when `markdownComposerEnabled` is active, otherwise requests XComponent focus (avoiding eager `.defaultFocus(true)` races).

## 4. Real-Device Verification Matrix & A/B Benchmark (`DAL-W20`, G2–G7)

> Executed 2026-12-31 on `DAL-W20` (`HarmonyOS 7.0.0.130`, `3036x1952`, full-screen tablet mode) using in-place `hdc install -r` against the same live Orca terminal tab (`2061x1443` surface, read-only with zero commands sent).

### 4.1 Measured A/B Comparison: `ArkWeb` vs `libghostty-ohos@0.1.1`

| Metric                                 | `ArkWeb` (`terminal.html`)          | `libghostty-ohos@0.1.1` (fixed wrapper) | Delta                                     |
| -------------------------------------- | ----------------------------------- | --------------------------------------- | ----------------------------------------- |
| Active UI surface node                 | `Web` (`2061x1443`)                 | `XComponent` (`2061x1443`)              | Native surface mounted (`0` fallback)     |
| App process count                      | `3` (`main` + 2 `:render` children) | `1` (`main` only, `0` child procs)      | **-2 renderer processes**                 |
| Main process PSS                       | `575,974 KB` (~562 MB)              | `385,807 KB` (~377 MB)                  | **-190,167 KB (-33.0%)**                  |
| `:render` child processes PSS          | `159,123 KB` (`37,785` + `121,338`) | `0 KB`                                  | **-159,123 KB (-100%)**                   |
| **Combined Total PSS**                 | **`735,097 KB` (~718 MB)**          | **`385,807 KB` (~377 MB)**              | **-349,290 KB (-47.5%)**                  |
| Combined Private Dirty                 | `156,672 KB` (~153 MB)              | `61,360 KB` (~60 MB)                    | **-95,312 KB (-60.8%)**                   |
| Main Native Heap PSS                   | `172,580 KB`                        | `164,659 KB`                            | `-7,921 KB (-4.6%)`                       |
| Main GL PSS                            | `96,280 KB`                         | `1,724 KB`                              | **-94,556 KB (-98.2%)**                   |
| Main Graph PSS                         | `46,880 KB`                         | `47,108 KB`                             | `+228 KB (+0.5%)`                         |
| Total Ashmem                           | `2,552 KB` (+ `2,336 KB` children)  | `13,448 KB`                             | `+8,560 KB`                               |
| `nweb` / `chromium` `hilog` lines      | `173` / `1,712`                     | **`0` / `0`**                           | Full Chromium elimination                 |
| `pasteboard` / `READ_PASTEBOARD` hits  | `16` / `0`                          | **`0` / `0`**                           | Zero silent clipboard reads               |
| `THREAD_BLOCK` / `JS_ERROR` / Crash    | `0` / `0` / `0`                     | **`0` / `0` / `0`** (8.5s sustained)    | Stable after lifecycle fix (see 4.2)      |
| `device-qa.mjs responsive --mode full` | PASS (`controls: 30`, `minH: 67`)   | PASS (`controls: 30`, `minH: 67`)       | Clean layout budget in tablet full-screen |

### 4.2 Real-Device Blocker Found & Fixed (`THREAD_BLOCK_6S`)

- **Initial Run B (pre-fix `6a41ddbc80`)**: After `liblibghostty_ohos.so` loaded and registered `libghostty Mono` / `libghostty Nerd Symbols`, the main thread immediately entered `THREAD_BLOCK_6S` appFreeze (`reportTimes: 9`, `durationTime: 23,982ms`, `processExit: 1`).
- **Root-cause mitigations applied in `GhosttyTerminalSurfaceView.ets`**:
  1. Removed `controller.setLinkListener(...)` (eliminates `TerminalController`'s 16ms `setInterval` calling native `drainPendingLinkActivation()` 60 Hz on the main thread);
  2. Removed redundant `this.applyVisualConfig()` inside `setAttachmentListener` (`bindNative()` already calls `applyConfig()` before firing attachment);
  3. Deferred `openStream(false)` via `setTimeout(..., 0)` so `XComponent.onLoad()` finishes cleanly before attaching the stream;
  4. Removed `.defaultFocus(true)` from `XComponent` (kept `.focusable(true)` and `.focusOnTouch(true)` to avoid racing `OH_InputMethodController_Attach` with initial layout).
- **Verified Run B2 (pre-T2-W1)**: Passed 8.5s watchdog window with `XComponent: 1`, `Web: 0`, `THREAD_BLOCK: 0`, `appFreeze: 0`, `JS_ERROR: 0`, `CPP_CRASH: 0`, `pasteboard: 0`. Both `onOutput` chunks (`len=100`, `len=246`) entered and exited `controller.feed()` cleanly at `cols=76, rows=23`.
- **Verified Route B Fork (2026-12-31, `DAL-W20`, C++ source build `harmony/libghostty-ohos/`)**:
  - **Minimal assets & hardening**: Vendored MIT fork with only the 9 mapped theme files (HAP size `44 MB`, down from `45 MB`), compiler/linker hardening flags (`-fstack-protector-strong -D_FORTIFY_SOURCE=2 -Wl,-z,relro,-z,now`), and zero `pasteboard` read APIs across `TerminalSurface.ets` and `GhosttyTerminalSurfaceView.ets`.
  - **Root-cause C++ fixes**:
    1. Added event-driven threadsafe `setLinkCallback` / `ClearLinkCallback` and completely removed `setInterval` 16ms polling from `TerminalController.ets`.
    2. Added native `Terminal::isViewportAtBottom() const` exposed through `TerminalController.isViewportAtBottom()`.
    3. Throttled `OH_InputMethodProxy_NotifyCursorUpdate` in `NotifyImeStateLocked()` (fires only when cursor rect moves > `0.5 px` or after IME attach/detach).
    4. Fixed a **teardown deadlock (`APP_INPUT_BLOCK` / `THREAD_BLOCK_6S`)** when switching away from `XComponent`: removed background-thread `NotifyImeStateLocked()` from `StartRenderLoop()`, removed eager `AttachImeLocked()` from `TryInitializeTerminalLocked()`, and guarded `NotifyImeStateLocked()` on `m_wantsIme`.
  - **Mount + Teardown Proof (`20.7s` full cycle)**: `XComponent: 1` (`2061x1443`), `Web: 0`, `procCount: 1`, `Total PSS 399,788 KB` (~390 MB, **-45.6%** vs `ArkWeb` `735,097 KB`), `Private Dirty 80,696 KB` (**-48.5%** vs `156,672 KB`), `GL PSS 3,356 KB` (**-96.5%** vs `96,280 KB`), `Native Heap 156,173 KB`, `Graph 69,156 KB`, `Ashmem 5,240 KB`.
  - **Zero errors on both mount AND teardown**: `THREAD_BLOCK: 0`, `APP_INPUT_BLOCK: 0`, `nextorcaAppFreeze: 0`, `JS_ERROR: 0`, `CPP_CRASH: 0`, `nweb: 0`, `chromium: 0`, `pasteboard: 0`, `READ_PASTEBOARD: 0`, **`ImsaKit: 0`** (down from `145` -> `33` -> **`0`**). `responsive --mode full` PASS after teardown (`controls: 1`, `minH: 113`); `tabCount` confirmed at `2`, `libghostty` toggle restored to `0`.

### 4.4 Route B v2/v3 Rendering & 120Hz Smooth Scroll Benchmark (`DAL-W20`, 562px live scrollback)

> Executed 2026-12-31 on `DAL-W20` (`HarmonyOS 7.0.0.130`, `120Hz`) on a temporary terminal tab populated with 50 `Enter` keys for live primary scrollback (`x=2005, y=637 <-> 1199`). Raw traces were streamed and deleted on device without storing dumps.

| Metric                                            |       `ArkWeb` (3 procs) |            Route B Before |                          Route B v2 |                                            **Route B v3** |
| ------------------------------------------------- | -----------------------: | ------------------------: | ----------------------------------: | --------------------------------------------------------: |
| Slow drag (`v=800`) eff FPS                       |            `12.6 / 16.1` |             `10.1 / 11.2` |                       `10.6 / 10.5` |                                       **`118.7 / 121.5`** |
| Slow drag `AcquireBuffer` `p50`                   |        `91.62 / 83.42ms` |       `107.52 / 107.96ms` |                  `108.55 / 99.59ms` |                   **`8.31 / 8.34ms`** (`<=10ms`: `99.2%`) |
| Slow drag `BLIT` (`UnmapBuffer-MapBuffer`) `p50`  |                      N/A | `34.96ms` (max `39.24ms`) |             `5.30ms` (max `8.30ms`) |                        **`2.15 / 2.18ms`** (max `6.67ms`) |
| Slow drag `INPUT_LAST->FLUSH_END` `p50`           |                      N/A |                 `28.64ms` |                            `5.78ms` |                                       **`2.67 / 2.70ms`** |
| Slow drag 4s CPU ticks (`utime+stime`)            |                    `271` |                     `189` |                                `82` |                            **`164`** (`-39.5%` vs ArkWeb) |
| Fast flick (`v=3500`) eff FPS                     |            `60.1 / 52.3` |             `44.3 / 42.0` |                       `50.4 / 44.6` |                                       **`129.2 / 135.0`** |
| Fast flick `AcquireBuffer` `p50`                  |        `16.56 / 16.69ms` |         `24.20 / 22.91ms` |                   `16.89 / 24.90ms` |                  **`8.32 / 8.32ms`** (`<=10ms`: `100.0%`) |
| Fast flick `BLIT` (`UnmapBuffer-MapBuffer`) `p50` |                      N/A | `19.20ms` (max `26.01ms`) |            `3.28ms` (max `12.59ms`) |                        **`1.94 / 2.36ms`** (max `5.02ms`) |
| Fast flick post-lift (`0..800ms`)                 | `9–10` frames (`~172ms`) |                `0` frames | `27 / 22` frames (8.3ms dup bursts) | **`96 / 96` frames** (`792ms`, `p50=8.31ms`, `dup<5ms=0`) |
| In-process crash / freeze / render errors         |                      `0` |                       `0` |                                 `0` |                                                   **`0`** |

- **v3 Architecture Highlights**: `-O2` + `native_vsync` pacing, direct `OH_Drawing_TextBlobCreateFromPosText` ASCII fast path, retained backing buffer with 1-row top/bottom overscan for sub-pixel drag/fling/settle, deferred `RequestBuffer` + 16-entry dirty-Y-band `Region` flush, native `GHOSTTY_RENDER_STATE_ROW_DATA_DIRTY` skip, TUI wheel/arrow scroll routing, and `notifyRender = false` eliminating the v2 `8.3ms` double-frame fling redundancy.
- **Native Concurrency/Deadlock Fixes Caught on Device**:
  1. **`SetConfig`/`LoadTheme`/`SetDensity` `SIGSEGV` race**: Main thread cleared `std::unordered_map m_bufferSyncedGen` without `m_surfaceMutex`. Replaced with fixed-size `std::array<SyncedGenSlot, 16>`, atomic `m_cacheInvalidated` consumed on render thread, and `m_surfaceMutex` guards.
  2. **IME tab-close `THREAD_BLOCK_6S` / `APP_INPUT_BLOCK` deadlock**: `OnSurfaceDestroyed`/`OnSurfaceHide`/`OnSurfaceShow`/`~TerminalHost`/`DispatchKeyEvent` held non-recursive `m_surfaceMutex` across IMF C-API calls while synchronous `HandleImeKeyboardStatus` re-entered `m_surfaceMutex`. Changed `m_imeVisible` to `std::atomic<bool>`, removed the lock in `HandleImeKeyboardStatus`, and moved all IMF C-API calls outside `m_surfaceMutex`.
- **CI Bootstrap**: `harmony/scripts/prepare-ghostty-vt.mjs --from-ohpm` downloads `libghostty-ohos@0.1.1` and verifies both HAR SHA-512 and extracted `libghostty_vt.a` SHA-256 without committing prebuilt binaries.

### 4.3 Matrix Status

| ID  | Check                                | Pass Criteria                                                                                   | Status                                                                                                                                     |
| --- | ------------------------------------ | ----------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------ |
| G1  | Build + boundary + license + privacy | `assembleHap` passes on `6.0.0(20)`; boundary passes; MIT compatible; `pasteboard` issue logged | **DONE** (`pasteboard` bypass in `6a41ddbc80`; `0` `pasteboard`/`READ_PASTEBOARD` hits on device)                                          |
| G2  | Chinese IME composition              | Pinyin pre-edit, commit, backspace, enter without dup/drop/garble                               | Pending manual QA                                                                                                                          |
| G3  | Full-screen TUI high refresh         | Claude Code / Codex / `vim` / `htop` smooth scroll, no corruption/crash                         | Pending manual QA                                                                                                                          |
| G4  | Multi-form-factor resize reflow      | Phone portrait/landscape, Tablet split, floating window drag                                    | Partial (tablet full `3036x1952` `responsive` PASS with live `XComponent` `2061x1443`; floating/phone pending)                             |
| G5  | Selection, copy, `TerminalKeyDock`   | Long-press copy, Ctrl/Esc/Arrow/Tab keys, `PasteButton` paste                                   | Pending manual QA                                                                                                                          |
| G6  | Hardware keyboard (`2in1` prep)      | Bluetooth keyboard `Ctrl+C/D/Z/L`, arrows, modifiers pass through                               | Pending manual QA                                                                                                                          |
| G7  | Perf benchmark vs ArkWeb             | Same device & replay trace: cold/warm first frame + 1 & 4 session memory footprint              | **1-session idle A/B DONE** (`385.8 MB` vs `735.1 MB` Total PSS, `-47.5%`; `1` vs `3` procs). 4-session & replay throughput still pending. |

## 5. Recommendation

- **Strong signal to continue investing in `libghostty-ohos` (`-47.5%` Total PSS, `-60.8%` Private Dirty, `-98.2%` GL PSS, 0 Chromium child processes on a single live session).**
- **Do NOT promote as default yet.** Keep behind the `Opt-in` experimental toggle until:
  1. ~~`TerminalSurface`'s direct `pasteboard.getDataSync()` call is replaced with a `PasteButton`-compliant wrapper~~ — **Resolved in `6a41ddbc80`**;
  2. ~~`THREAD_BLOCK_6S` mount deadlock in `GhosttyTerminalSurfaceView.ets`~~ — **Mitigated on `DAL-W20` (re-check link activation without 16ms polling)**;
  3. Terminal modes (`altScreen`, `applicationCursorKeysMode`, `kittyKeyboardFlags`, `bracketedPasteMode`) and scroll state are evaluated/bridged;
  4. G2 (Chinese IME), G3 (live TUI stress), G5 (selection/copy), G6 (Bluetooth keyboard), and 4-session benchmarks are completed manually.
