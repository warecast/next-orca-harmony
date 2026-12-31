# Third-Party Notices

This repository and its HarmonyOS binary releases (`.hap` / `.app`) incorporate open-source software from the following upstream and third-party projects.

## 1. Upstream Orca (`stablyai/orca`)

- **License**: MIT License
- **Copyright**: Copyright (c) 2026 Lovecast Inc.
- **Repository**: <https://github.com/stablyai/orca>
- **Full text**: See [LICENSE](./LICENSE) in the repository root.

> **Trademark & Affiliation Notice**: "Orca", `orca.dev`, and related official marks belong to Lovecast Inc. / Stably AI. PodPilot (`io.github.warecast.nextorca`) is an independent open-source multi-protocol HarmonyOS client (Remote Terminal & Agent Manager) supporting Orca, Herdr, tmux, and extensible backends, and is not affiliated with or endorsed by Lovecast Inc. / Stably AI.

## 2. Embedded HarmonyOS Native Dependencies (`liborca_tsnet.so`)

The prebuilt `.hap` / `.app` packages include `liborca_tsnet.so`, built from `harmony/tailscale-go/` and incorporating:

- **Tailscale (`tailscale.com`)** — BSD-3-Clause License  
  Copyright (c) Tailscale Inc & AUTHORS  
  <https://github.com/tailscale/tailscale>
- **WireGuard Go (`github.com/tailscale/wireguard-go`)** — MIT License  
  Copyright (c) WireGuard LLC  
  <https://github.com/tailscale/wireguard-go>
- **gVisor (`gvisor.dev/gvisor`)** — Apache License 2.0  
  Copyright (c) The gVisor Authors  
  <https://github.com/google/gvisor>
- **Go Standard Library & `golang.org/x/crypto`** — BSD-3-Clause License  
  Copyright (c) The Go Authors  
  <https://go.dev/LICENSE>

The complete list of direct and transitive Go modules compiled into `liborca_tsnet.so` is pinned in [`harmony/tailscale-go/go.mod`](./harmony/tailscale-go/go.mod) and `harmony/tailscale-go/go.sum`.

## 3. Experimental Native Terminal Module (`harmony/libghostty-ohos/`)

The opt-in native terminal engine (Route B) vendors and builds a PodPilot-maintained fork of:

- **`libghostty-ohos`** — MIT License  
  Copyright (c) 2026 wiedymi  
  <https://github.com/wiedymi/libghostty-ohos> (full license in [`harmony/libghostty-ohos/LICENSE`](./harmony/libghostty-ohos/LICENSE))
- **Ghostty / `libghostty-vt`** — MIT License  
  <https://github.com/ghostty-org/ghostty>
- **simdutf** — Apache-2.0 OR MIT License  
  <https://github.com/simdutf/simdutf>
- **Google Highway** — Apache-2.0 OR BSD-3-Clause License  
  <https://github.com/google/highway>
- **Symbols Nerd Font Mono 3.4.0** — bundled glyph fallback font (`harmony/libghostty-ohos/src/main/resources/rawfile/fonts/SymbolsNerdFontMono-Regular.ttf`)  
  <https://github.com/ryanoasis/nerd-fonts>

Only the 9 theme files mapped by PodPilot (`Aizen_Dark`, `Aizen_Light`, `TokyoNight`, `Catppuccin_Mocha`, `Catppuccin_Latte`, `Dracula`, `Nord`, `Gruvbox_Dark`, `iTerm2_Solarized_Light`) are vendored. The `libghostty_vt.a` static archive stays gitignored under `harmony/libghostty-ohos/prebuilt/`.

## 4. Fonts & Web/Mobile Bundled Assets

See [docs/site/THIRD_PARTY_NOTICES.md](./docs/site/THIRD_PARTY_NOTICES.md) for upstream asset notices (including Geist Font under SIL Open Font License 1.1) and root `package.json` for JavaScript/TypeScript dependencies bundled into `orca-mobile.js` and `terminal.html`.
