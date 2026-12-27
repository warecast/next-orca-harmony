# PodPilot 更新说明模板

将下方版本段复制到 `harmony/CHANGELOG.md` 顶部，替换版本号、日期和方括号内的内容。

## 填写规则

- 只写面向最终用户的可见变化；省略无内容的分类标题和条目。
- 中英文逐项 1:1 对应（相同分类、相同条数、相同顺序）。
- 使用纯文本：不使用反引号、加粗、嵌套列表、内联 HTML、代码符号、内部组件/接口名或 PR/Issue 编号（应用内「关于」页按纯文本渲染）。
- 首条中文说明控制在前 20 字内表达核心变化；中英文各自控制在 500 字符以内（建议 <= 450 字符）。
- 仅记录用户可感知的功能更新、体验优化与问题修复；内部重构、构建脚本、CI 调整或工程备注请放在 PR 描述与提交说明中。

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
