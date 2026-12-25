## Summary

<!-- Briefly describe what changed and why. -->

## Linked Issue

<!-- e.g. Fixes #123 or Closes #123 (remove if not applicable) -->

Fixes #

## Environment & Testing

- **DevEco Studio / SDK version**: <!-- e.g. DevEco Studio 26.0.1 / API 26 -->
- **Tested device & HarmonyOS version**: <!-- e.g. Mate 70 Pro / HarmonyOS 6.0, or "Emulator / build-only" -->

## Checklist

- [ ] `pnpm check:changed` passes
- [ ] `node harmony/i18n/generate-i18n.mjs --check` passes (if UI copy or locales changed)
- [ ] `pnpm harmony:regression` passes (if adapter / terminal / composer logic changed)
- [ ] Built cleanly with DevEco Studio or `node harmony/scripts/harmony-dev.mjs --build-only`
- [ ] Device regression verified (check what applies):
  - [ ] Phone (portrait)
  - [ ] Tablet (landscape split view)
  - [ ] Floating window / split-screen resizing
- [ ] Release notes in `harmony/CHANGELOG.md` follow `harmony/RELEASE_NOTES_TEMPLATE.md` (if user-facing release change)
- [ ] Public/private repo boundary clean: no `.sign/`, `docs/legal/`, `private-store-assets/`, signing keys, or AGC-only assets staged/committed
- [ ] Added redacted before/after screenshots or screen recording below (for UI changes)

## Screenshots / Screen Recording

<!-- Attach redacted before/after visuals for UI changes, or remove this section if not applicable. -->
