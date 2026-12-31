## Summary / 改动说明

<!-- Briefly describe what changed and why. / 请简述本次改动内容与原因。 -->

## Linked Issue / 关联议题

<!-- e.g. Fixes #123 or Closes #123 (remove if not applicable) / 如不适用请删除。 -->

Fixes #

## Environment & Testing / 环境与测试

- **DevEco Studio / SDK version / 工具与 SDK 版本**: <!-- e.g. DevEco Studio 6.0 / HarmonyOS 6.0 (API 20+) -->
- **Tested device & HarmonyOS version / 测试设备与系统版本**: <!-- e.g. Mate 70 Pro / HarmonyOS 6.0, or "Emulator / build-only" -->

## Checklist / 自查清单

- [ ] `pnpm check:changed` passes / 通过
- [ ] `node harmony/i18n/generate-i18n.mjs --check` passes (if UI copy or locales changed) / 若改动文案或语言包则通过
- [ ] `pnpm harmony:regression` passes (if adapter / terminal / composer logic changed) / 若改动适配、终端或输入框逻辑则通过
- [ ] Built cleanly with DevEco Studio or `pnpm harmony:dev -- --build-only` / 编译构建通过
- [ ] Device regression verified (check what applies) / 真机或模拟器已验证（勾选适用项）：
  - [ ] Phone (portrait) / 手机竖屏
  - [ ] Tablet (landscape split view) / 平板横屏分栏
  - [ ] Floating window / split-screen resizing / 悬浮窗或分屏缩放
- [ ] Release notes in `harmony/CHANGELOG.md` follow `harmony/RELEASE_NOTES_TEMPLATE.md` (if user-facing release change) / 如含面向用户的发版变更则符合模板
- [ ] `pnpm harmony:check-boundary` passes (no signing keys, private credentials, personal emails, or machine-local paths) / 公开仓边界检查通过
- [ ] Added redacted before/after screenshots or screen recording below (for UI changes) / UI 改动已附脱敏前后对比截图或录屏

## Screenshots / Screen Recording / 脱敏截图或录屏

<!-- Attach redacted before/after visuals for UI changes, or remove this section if not applicable. / UI 改动请附脱敏视觉证明，无则可删除本节。 -->
