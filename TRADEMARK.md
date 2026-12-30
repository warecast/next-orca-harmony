# Trademark & Brand Asset Policy

PodPilot's **source code** is open source (`harmony/` under [Apache-2.0](./harmony/LICENSE); upstream Orca core under [MIT](./LICENSE)). However, open-source code licenses do **not** grant rights to use project trademarks, product branding, or store identity assets (see Apache-2.0 Section 6).

## Reserved Marks & Visual Assets

The following identifiers and visual assets are reserved by the PodPilot maintainers (`warecast`) and are **excluded** from the Apache-2.0 / MIT code grants:

- The **PodPilot** product name and official logos/icons (`harmony/AppScope/resources/base/media/` including default and alternate PodPilot Glass icons, `harmony/entry/src/main/resources/base/media/startIcon.png`, `docs/assets/store-icon-216.png`).
- Official store listing screenshots and promotional artwork under `docs/assets/`.
- Official distribution identifiers: HarmonyOS bundle name `io.github.warecast.nextorca` and domain `podpilot.cn`.

## Permitted Use

- Referring to PodPilot accurately to describe compatibility, origin, or attribution (for example, "Built from PodPilot source" or reproducing `NOTICE`).
- Building personal or internal debug packages from source for your own devices.

## Not Permitted Without Prior Written Permission

- Publishing modified or unmodified builds to Huawei AppGallery or other app stores under the **PodPilot** name, official app icons, or official store screenshots in a way that implies official affiliation or misleads users.
- Representing a fork or third-party push/relay deployment as an official PodPilot service.

If you redistribute a public fork or build to an app store, please replace the application name, icons, store visuals, and `bundleName` with your own distinct identity while retaining all required `LICENSE`, `NOTICE`, and `THIRD_PARTY_NOTICES.md` attributions.

## Fork Replacement & Build-Time Config Checklist

When maintaining a public fork or self-hosted distribution, review and replace:

- `harmony/AppScope/app.json5`: `bundleName` and `vendor`.
- `harmony/entry/src/main/module.json5`: AGC `client_id` metadata and AppLinking `host` (`podpilot.cn`).
- Visual & sponsorship assets: `docs/assets/`, `SPONSOR.md`, `.github/FUNDING.yml`, and `docs/assets/wechat-tip-qr.jpg` (excluded from code license grants).
- Optional build-time environment variables consumed by `harmony/scripts/local-build-metadata.mjs` (writes gitignored `local-build-metadata.generated.ets`; empty by default in OSS builds):
  - `HARMONY_PUSH_GATEWAY_URL`: canonical `https://` origin shown in notification setup and privacy policy text (defaults to placeholder `https://push.example.com` when unset).
  - `HARMONY_APP_ICP_FILING`: optional store filing string displayed in Settings -> About.

## Third-Party Marks

"Orca", `orca.dev`, and related official marks belong to Lovecast Inc. / Stably AI. Third-party protocol and tool names such as "Herdr", "tmux", and "Tailscale" belong to their respective owners. PodPilot is an independent multi-protocol community HarmonyOS client and is not affiliated with or endorsed by Lovecast Inc. / Stably AI or those projects.
