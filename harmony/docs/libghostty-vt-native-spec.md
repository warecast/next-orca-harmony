# Route C Spec: First-Party `libghostty-vt` Native HAR (`podpilot-ghostty-vt`)

Status: **Wave C0 + C1 Foundation** (branch: `feat/libghostty-vt-native`)
Upstream pin: `ghostty-org/ghostty` tag `vt-1.1.0` (`58deb5fb92503433c9da25047f9e7932b0ef1a2c`, MIT)

## 1. Goal & Cutover Contract

Route C replaces the Route B fork (`harmony/libghostty-ohos/`) with a first-party, Apache-2.0 HarmonyOS HAR (`harmony/podpilot-ghostty-vt/`) built directly against the official `libghostty-vt` 1.1+ C ABI.

To keep migration low-risk and reversible, Route C enforces **100% public API drop-in parity** with Route B's `TerminalController`:

- ArkTS callers (`GhosttyTerminalSurfaceView.ets`, `TerminalPane.ets`) keep the same method signatures and lifecycle contract.
- `harmony/scripts/ghostty-vt-native-regressions.mjs` automatically parses every public method in Route B `TerminalController.ets` and asserts Route C implements it.
- Cutover swaps one dependency in `harmony/entry/oh-package.json5` and removes `harmony/libghostty-ohos/` only after Route C passes all G1–G7 device gates.

## 2. Architecture

```text
GhosttyTerminalSurfaceView.ets (PodPilot UI, PasteButton-compliant)
        |
        v
podpilot-ghostty-vt/src/main/ets/TerminalController.ets
        |  (zero setInterval polling, zero pasteboard reads)
        v
podpilot_ghostty_napi.cpp (OH_NativeXComponent + NAPI + TSFN)
        |---> GhosttyVtSession (C++17 wrapper over official vt-1.1.0 C API)
        |       - GhosttyTerminal, GhosttyRenderState, GhosttyScrollbar
        |       - ghostty_terminal_mode_get() -> native modes (no regex parser needed)
        |       - GhosttyKeyEncoder (planned C3)
        |---> ISurfaceRenderer (pluggable backend interface)
                - C2a: NativeDrawingDirtyRenderer (dirty-row OH_Drawing)
                - C2b: GlesAtlasRenderer (GLES 3.0 glyph atlas for 120Hz / 2in1)
```

## 3. Hard Safety & Engineering Rules Learned from Route B

1. **Zero silent clipboard reads**: never import/call `pasteboard.getDataSync()`, `hasDataSync()`, or `getData()` inside the HAR. Clipboard writes stay explicit; reads stay behind HarmonyOS `PasteButton`.
2. **Zero 16ms polling**: links, PTY replies, and future mode changes travel via `napi_threadsafe_function` (`napi_tsfn_nonblocking`) or explicit synchronous getters.
3. **Never call IME APIs from the render thread**: `OH_InputMethodController_Attach` and `OH_InputMethodProxy_Notify*` run strictly on the main thread and only when `m_wantsIme == true` (prevents `APP_INPUT_BLOCK` / `THREAD_BLOCK_6S` on tab switch teardown).
4. **No committed binaries**: `harmony/podpilot-ghostty-vt/prebuilt/` and `.cache/ghostty-vt/` remain gitignored; build locally/in CI via `harmony/scripts/build-libghostty-vt.mjs`.
5. **Hardened shared library**: compile with `-fstack-protector-strong -D_FORTIFY_SOURCE=2` and link with `-Wl,-z,relro,-z,now`.

## 4. Phased Roadmap (C0–C4)

| Wave   | Scope                                                                                                                                                             | Exit Gate                                                                   |
| ------ | ----------------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------- |
| **C0** | Upstream `vt-1.1.0` pinned cross-build script, spec, HAR scaffold                                                                                                 | `build-libghostty-vt.mjs --dry-run` + boundary/regression pass (**DONE**)   |
| **C1** | First-party `GhosttyVtSession` + `ISurfaceRenderer` + `podpilot_ghostty_napi.cpp` + drop-in `TerminalController`                                                  | Parity test vs Route B + zero `wiedymi`/pasteboard/`setInterval` (**DONE**) |
| **C2** | Implement `NativeDrawingDirtyRenderer` (dirty-row damage tracking) + optional `GlesAtlasRenderer` (GLES 3.0)                                                      | First real-device render of `vt-1.1.0` on `DAL-W20`                         |
| **C3** | Native `OH_InputMethodController` (lazy main-thread attach, CJK pre-edit), `GhosttyKeyEncoder` for `2in1`/Bluetooth keyboards, native OSC 8 link hits & selection | Pass G2, G3, G5, G6 on `DAL-W20`                                            |
| **C4** | 4-session concurrency & 120Hz throughput A/B benchmark vs Route B & ArkWeb; swap `entry/oh-package.json5` and delete `harmony/libghostty-ohos/`                   | Route C matches/beats Route B PSS (`<= 400 MB`) & cuts frame time           |

## 5. Cutover Checklist (Route B -> Route C)

- [ ] Build `libghostty_vt.a` (`vt-1.1.0`) via `node harmony/scripts/build-libghostty-vt.mjs`.
- [ ] Replace `GhosttyTerminalSurfaceView.ets` import from `'libghostty-ohos'` to `'podpilot-ghostty-vt'`.
- [ ] Replace JS-side `TerminalOutputModeTracker` fallback with native `controller.getNativeModes()`.
- [ ] Update `harmony/build-profile.json5` and `harmony/entry/oh-package.json5`.
- [ ] Update `THIRD_PARTY_NOTICES.md` (remove `wiedymi/libghostty-ohos` attribution once deleted).
- [ ] Run `pnpm harmony:regression`, `pnpm harmony:check-boundary`, and `DAL-W20` G1–G7 matrix.
