# PodPilot 更新说明模板

将下方版本段复制到 `harmony/CHANGELOG.md` 顶部，替换版本号、日期和方括号内的内容。

## 填写规则

- 只写面向最终用户的可见变化；省略无内容的分类标题和条目。
- **AppTest 与正式版共用同一份用户文案**：AppTest `testDesc` 与 AppGallery `新版本特性` 同源导出（仅 `testDesc` 自动加 `vX.Y.Z ` 前缀），上游同步 PR 须改写为用户可感知的结果，不得直接粘贴“同步上游修复”或 PR 列表。
- 中英文逐项 1:1 对应（相同分类、相同条数、相同顺序）。
- 使用纯文本：不使用反引号、加粗、嵌套列表、内联 HTML、代码符号、内部组件/接口名或 PR/Issue 编号（应用内「关于」页按纯文本渲染，AGC 也不会保留排版）。
- 首条中文说明控制在前 20 字内表达核心变化（AGC 版本说明上限 30 字符，含版本号前缀）。
- 中英文各自控制在 500 字符以内（建议 ≤ 450 字符），避免 AGC 截断。
- 严格排除以下非用户内容（改放 PR 描述、提交说明、`docs/harmony-appgallery-release-guide.md` 或 `docs/legal/agc-review-notes/`）：
  - 备案/审核/合规事项：工信部 ICP 备案号、软著/电子版权、审核备注、隐私政策/合规模板日期、权限声明或后台模式清理、商店关键词与截图。
  - 发版/分发/构建/CI 运维：`harmony:beta`、AppTest `taskId`/`stop-old`、GitHub Release 竞态、签名、压缩开关、DevEco/Windows 工具链。
  - 内部实现与未经验证的数据：组件/页面/函数名、RPC 名、`module.json5`、框架迁移、CodeLinter 告警、无 release 产物实证的性能/体积数字。
- 正式上架华为应用市场时，避免出现「Beta / 测试版 / 内部试用」「VPN / 翻墙 / 科学上网」「Orca 官方」等字样（`harmony:beta` 的合规守卫会自动阻断禁用词与排版残留）。

## [X.Y.Z] - YYYY-MM-DD

### 中文更新说明

#### 新增功能

- [简短标题]：可在[入口]完成[用户操作或效果]。

#### 功能更新

- [功能名称]支持[新能力/新规则]，[适用条件或兼容性说明]。

#### 问题修复

- 修复[触发条件]下[用户看到的异常现象]。

#### 体验优化

- 优化[场景/页面]的[具体交互、显示或响应体验]。

#### 使用提示

- [最低桌面端版本要求、操作步骤或已知限制；无则删除本节。]

### English Release Notes

#### New Features

- [Short title]: [Action or outcome] from [entry point].

#### Updates

- [Feature] now supports [new capability or behavior], with [requirements or notes].

#### Bug Fixes

- Fixed [visible issue] when [trigger condition].

#### Improvements

- Improved [specific interaction, display, or responsiveness] in [scenario].

#### Notes for Users

- [Desktop version requirements, steps, or limitations; omit if none.]
