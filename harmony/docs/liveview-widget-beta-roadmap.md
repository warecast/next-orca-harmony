# Live View Kit & Form Kit 优化需求清单（公测版交接）

本文档记录 PodPilot 在后续公测版 / 架构重构分支中，进一步发挥 HarmonyOS `LiveViewKit`（实况窗）与 `FormKit`（桌面卡片）能力的优化需求与验收标准。当前正式版 `v2027.1.1` 保持稳定基线，不在本轮做卡片与实况窗大改。

## 一、背景与当前状态

- 当前已具备：`2×2 / 2×4 / 4×4` 状态卡片、`2×2 / 2×4` 快捷启动卡片、`postCardAction('router' | 'call')` 跳转与停止运行中 Agent（带本地 `widgetCallToken` 校验）、API 26+ 自定义实况窗展开卡片（`OrcaLiveViewCardAbility` / `LiveViewCardPage`）、系统托管计时器 `liveView.timer` 与频控重试（`1003500008`）。
- 已知差距：桌面卡片与实况窗尚未打通“原地审批”、退后台/杀进程后的真·实时更新闭环、应用内一键加卡片及真实进度/耗时展示。

## 二、实况窗（Live View Kit）待办

1. **待审批快捷处理（`needs-you` / `approval`）**
   - 为待审批状态提供更低摩擦的处理入口（优先评估系统支持的实况窗动作与一键直达审批弹窗），减少跳主界面后的多步点击。
2. **后台 / 杀进程后的离线生命周期接管（Push Kit `pushType: 7`）**
   - 当用户显式开启离线推送网关时，评估由服务端 `pushType: 7` 接管实况窗创建、状态更新与结束生命周期，避免进程被终止时受 `LifeCycleMode.AUTO_STOP_WHEN_APP_TERMINATE` 影响直接消失。
   - **已知缺陷修复**：`cloud/apps/push/src/providers/hms/hms-client.ts` 中 `PODPILOT_LIVE_VIEW_ICON` 仍指向旧资源名 `live_view_orca_badge.png`，需同步改为 `live_view_podpilot_badge.png`（与客户端 `harmony/entry/src/main/resources/rawfile/live_view_podpilot_badge.png` 一致），否则服务端实况窗胶囊图标会丢失。
3. **动态感、真实进度与多任务优先级**
   - 将 `LiveViewCardPage.ets` 中静态写死的 `Progress({ value: 28, total: 100, type: ProgressType.Ring })` 替换为真实步骤/进度映射或与状态一致的视觉表达，并在自定义展开卡片中显式呈现运行耗时（与 `liveView.timer` 保持一致）。
   - 优化多任务聚合时的槽位优先级（`approval` / `error` > `working` > `done`），评估在低功耗约束下是否启用系统轻量 `LoadingProgress` 并做真机帧率与功耗验证。

## 三、桌面卡片（Form Kit）待办

1. **卡片内原地一键审批（Allow / Deny）**
   - 复用现有 `postCardAction('call')` 与 `widgetCallToken` 校验机制（与 `cancelAgentTurn` 并行），支持在桌面卡片直接处理非高危审批请求；涉及敏感操作或设备未解锁时仍回退至 App 内确认与生物识别保护。
2. **应用内一键添加卡片与按主机/协议定制**
   - 接入 `formProvider.requestPublishForm`，在设置页或引导页提供一键添加到桌面能力。
   - 支持单张状态卡片独立绑定目标主机或协议（例如分别关注不同协议后端），不再强制全部显示全局聚合。
3. **退后台后的刷新闭环（Push Kit `pushType: 1` / 数据代理）**
   - 当前 `OrcaFormAbility.onUpdateForm` 仅重绘本地缓存快照，`updateDuration: 1` 最快 30 分钟触发且无法拉新数据。
   - 评估接入 Push Kit `pushType: 1`（卡片刷新推送）或数据代理，补齐 App 冻结/终止后的卡片内容更新能力。
4. **快捷启动卡片上下文感知**
   - 在 `OrcaQuickLaunchCard.ets` 中除固定新建/语音入口外，动态展示最近活跃的 1–2 个工作区或主机直达项。

## 四、验收与验证标准

- **场景覆盖**：前台在线、退后台冻结、进程被杀（开启推送网关时）、弱网重连后恢复。
- **形态与主题**：手机竖屏、平板横屏、锁屏展开态、状态栏胶囊态；浅色与深色模式均无截断或对比度缺陷。
- **资源与功耗**：确认服务端实况窗胶囊图标显示正常；若引入 `LoadingProgress` 或额外动效，需在真机采集空闲与运行态 CPU / 功耗对比，确保不回归卡顿与耗电。
- **安全边界**：所有 `call` 后台动作必须校验 `widgetCallToken`，敏感审批不得绕过生物识别或锁屏保护。
