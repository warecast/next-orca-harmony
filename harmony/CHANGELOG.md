# PodPilot (HarmonyOS) 更新日志 / Changelog

每次发布测试版或正式版前，请在对应版本号标题（如 `## [0.1.4] - YYYY-MM-DD`）下填写中英文更新说明。
发版脚本（`harmony:release` / `harmony:ship` / `agc:submit`）与应用内“关于”页会自动读取本文件。

## [0.1.5] - 2026-12-10

### 中文更新说明

- 根治外网 Tailscale 自动切换与连接稳定性：配对及每次连上主机时自动持久化服务端 Tailscale/VPN 地址；未同步地址时通过内置 Tailscale 在线节点列表进行端到端加密验签发现并自动回填；诊断日志新增内置 Tailscale 状态及多路径候选拨号日志。
- 全面升级「反馈与诊断」与系统分享：修复文本分享卡片缺少摘要/标签导致预览为空的问题并移除冗余 PDF 导出；新增默认开启且可随时关闭（Opt-out）的本地日志采集开关与隐私声明（仅存沙箱、约 512 KB 循环上限、导出自动脱敏、绝不自动上传）；扩展 `unhandledRejection` 与卡顿/终止系统事件订阅及 Tailscale/网络/通知/实况窗 `appLog` 埋点；新增分类与问题描述引导、`.log` 诊断包导出、一键复制摘要、应用内脱敏日志分级预览与过期导出文件自动清理。

### English Release Notes

- Fixed external-network Tailscale auto-failover and connection stability: automatically persist desktop Tailscale/VPN endpoints on pair and connect, fall back to E2EE-verified Tailnet peer discovery when an offline host lacks `vpnEndpoint`, and include embedded Tailscale status plus multipath dial traces in exported diagnostics.
- Upgraded Feedback & Diagnostics and ShareKit text preview: populated `description`/`label` on ShareKit text records and removed the redundant PDF export and text-share buttons; added a default-on opt-out diagnostic log toggle with clear local-sandbox privacy guarantees (~512 KB cap, auto-redacted, never auto-uploaded); expanded `unhandledRejection` & `hiAppEvent` jank/kill capture plus `appLog` traces across Tailscale, network, notifications, and Live View; added guided issue category/note composer, one-tap summary copy, in-app redacted log viewer with filters, and automatic stale export file cleanup.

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
