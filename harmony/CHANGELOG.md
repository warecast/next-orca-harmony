# PodPilot (HarmonyOS) 更新日志 / Changelog

每次发布测试版或正式版前，请在对应版本号标题（如 `## [0.1.4] - YYYY-MM-DD`）下填写中英文更新说明。
发版脚本（`harmony:release` / `harmony:ship` / `agc:submit`）与应用内“关于”页会自动读取本文件。

## [Unreleased]

## [0.1.4] - 2026-12-10

### 中文更新说明

- 新增「反馈与诊断」日志收集：支持 Hilog、HiAppEvent 崩溃/卡死订阅、脱敏 `.log` 导出分享与 GitHub 问题反馈；新增「关于」页本版更新说明。
- 修复远程 TSQ 机器人头像退化为字母，以及设备已连接但智能体仍显示离线的同步问题。
- 优化通知与实况窗文本，自动剥离 Markdown 并限制长度；修复 BOT / Agent 别名图标并替换缺省通讯录图标。
- 优化「我的设备」「工作区」「用量」与「关于」页，隐藏未完成管理入口并修复三点菜单；测试版彻底屏蔽演示模式，实况窗迁至诊断测试区。
- 适配手机端与折叠屏布局（字号、悬浮导航宽度、分栏阈值及卡片密度）。

### English Release Notes

- Added Feedback & Diagnostics log collection (Hilog, HiAppEvent crash/freeze watcher, redacted `.log` export, pre-filled GitHub issues) and in-app What's New release notes in About.
- Fixed bot avatars falling back to initials over remote TSQ connections and stale offline status in Agents after host connection.
- Stripped raw Markdown and bounded notification/Live View text length; expanded BOT/Agent icon alias resolution and replaced the contacts-like fallback symbol.
- Refined Devices, Workspaces, Usage, and About screens (removed unfinished Manage entry, fixed the three-dot menu, gated Demo Mode to debug builds, moved Live View lab to Diagnostics, aligned Usage meters & OpenCode/MiniMax icons).
- Improved HarmonyOS phone (`sm`) and foldable (`md`) responsiveness across typography, floating tab width, split-pane thresholds, and card density.

## [0.1.3] - 2026-12-09

### 中文更新说明

- 优化邀请测试发布链路与 HarmonyOS 鸿蒙基础连接稳定性。

### English Release Notes

- Improved invite-test publishing workflow and core HarmonyOS connectivity stability.
