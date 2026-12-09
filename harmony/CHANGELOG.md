# PodPilot (HarmonyOS) 更新日志 / Changelog

每次发布测试版或正式版前，请在对应版本号标题（如 `## [0.1.4] - YYYY-MM-DD`）下填写中英文更新说明。
发版脚本（`harmony:release` / `harmony:ship` / `agc:submit`）与应用内“关于”页会自动读取本文件。

## [Unreleased]

### 中文更新说明

- 新增反馈与日志收集：在「反馈与诊断」页面接入系统 Hilog、HiAppEvent 崩溃/卡死订阅与未捕获 ArkTS 异常记录，支持一键导出并分享脱敏 `.log` 诊断包、直达 GitHub 问题反馈及清理本地日志。
- 新增版本更新说明管线：建立 `harmony/CHANGELOG.md` 规范，自动同步到 GitHub Release、AGC 邀请测试「新版特性」及应用内「关于」页的「本版更新说明」。
- 优化通知与实况窗文本：自动剥离 Markdown 格式字符并收敛折叠/展开内容长度（展开最多 4 行 / 160 字），确保通知简洁易读。
- 修复 BOT / 智能体图标：支持更多 Agent 别名与大小写归一化匹配，并将缺省“通讯录”图标（`person_2`）替换为鸿蒙官方 AI 对话图标（`AI_message`）。
- 适配手机与折叠屏（一多布局）：按 `sm`/`md`/`lg` 断点分级页头字号与卡片密度，放宽窄屏底部悬浮导航宽度，修正折叠屏 `md` 分栏最小宽度冲突，并在横向紧凑窗口下自动折叠会话副标题。

### English Release Notes

- Feedback & diagnostic logging: integrated Hilog, HiAppEvent crash/freeze watchers, and ArkTS unhandled-error capture with redacted `.log` bundle export/share, pre-filled GitHub feedback, and local log cleanup under Feedback & Diagnostics.
- Structured release notes pipeline: introduced `harmony/CHANGELOG.md`, automatically feeding GitHub Releases, AGC App Test `newFeatures`, and the in-app About page's What's New card.
- Notification text cleanup: stripped raw Markdown syntax and capped notification summary & expanded body length (max 4 lines / 160 chars), plus Live View text sanitization.
- BOT / Agent icon fixes: expanded `resolveAgentIcon` alias/case matching and replaced the contacts-like `person_2` fallback symbol with HarmonyOS's `AI_message` icon.
- Multi-device adaptation: tuned responsive `sm`/`md`/`lg` header typography, card density, phone floating tab width, `md` split-pane thresholds, and compact-height session headers.

## [0.1.3] - 2026-12-10

### 中文更新说明

- 修复远程 TSQ 连接下机器人头像偶发退化为字母的问题（串行队列读取、去重重试与 ForEach 状态签名刷新）。
- 修复设备已连接但智能体仍显示离线、需进入设备页再切回才恢复在线的状态同步问题。
- 优化「我的设备」与「我的」页面：隐藏未完成的「管理」入口，修复右上角「···」菜单无响应问题，并将「工作区」移出「网络与连接」分组。
- 实况窗测试入口迁移至「反馈与诊断」白名单测试区，演示模式仅限本地 Debug 构建开启并在测试/发布版彻底屏蔽。
- 优化「用量」页图标与进度条对齐，修复 OpenCode Go / MiniMax 等提供方图标缺失与重复问题。
- 更新应用「关于」页与仓库 README 中的 PodPilot 图标与项目信息。

### English Release Notes

- Fixed bot avatars falling back to initials over remote TSQ connections via serialized avatar reads, retry/dedup, and ForEach state keys.
- Fixed stale offline status in Agents view after TSQ/host connection without requiring a device-screen roundtrip.
- Simplified device cards (removed unfinished Manage entry), fixed the top-right three-dot menu button, and moved Workspaces out of Network & Connection.
- Moved Live View beta controls into Diagnostics and hard-gated Demo Mode to local debug builds only.
- Aligned Usage meter rows and fixed missing/duplicate provider icons (OpenCode Go, MiniMax).
- Updated About screen and README with PodPilot app icon and project metadata.
