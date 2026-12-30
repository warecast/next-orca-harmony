<p align="left">
  <img src="./harmony/entry/src/main/resources/base/media/startIcon.png" alt="PodPilot" width="88" height="88" />
</p>

# PodPilot

**远程终端与智能体管理 · 本地优先多协议鸿蒙客户端**  
_PodPilot — Remote Terminal & Agent Manager (HarmonyOS NEXT · Orca, Herdr, tmux & extensible backends such as Rex)_

> **非官方社区声明 / Unofficial Notice**  
> **PodPilot** 是支持多协议的独立开源鸿蒙（HarmonyOS NEXT）客户端，当前内置 **Orca**（基于 MIT 协议的开源项目 [`stablyai/orca`](https://github.com/stablyai/orca)）、**Herdr**（SSH / `tsnet` 加密桥接）与 **tmux**（SSH `tmux -C` 控制模式），并基于统一协议契约与 `OSC 7501` 持续扩展 **Rex** 等后端；与 Lovecast Inc. / Stably AI 或其他上游项目无隶属或官方合作关系。  
> **PodPilot** is an independent open-source HarmonyOS client for local-first remote terminals and AI agents, supporting **Orca** (built on [`stablyai/orca`](https://github.com/stablyai/orca), MIT License), **Herdr** (over SSH/`tsnet`), and **tmux** (`tmux -C` control mode over SSH), with an extensible backend architecture and `OSC 7501` observer for **Rex** and future protocols. It is not affiliated with or endorsed by Lovecast Inc. / Stably AI or other upstream projects.

<p align="left">
  <img src="https://img.shields.io/badge/HarmonyOS-6.0%2B%20(API%2020%2B)-0A59F7?style=flat" alt="HarmonyOS 6.0+ (API 20+)" />
  <a href="https://appgallery.huawei.com/app/detail?id=io.github.warecast.nextorca"><img src="https://img.shields.io/badge/AppGallery-%E6%AD%A3%E5%BC%8F%E7%89%88%20v0.1.38-0A59F7?style=flat" alt="AppGallery 正式版 v0.1.38" /></a>
  <a href="https://appgallery.huawei.com/apptest/7SuxZzbPYOb"><img src="https://img.shields.io/badge/App%20Test-v2026.12.6%20%E5%B7%B2%E5%BC%80%E6%94%BE-07C160?style=flat" alt="App Test v2026.12.6 已开放" /></a>
  <a href="https://github.com/warecast/next-orca-harmony/releases"><img src="https://img.shields.io/github/v/release/warecast/next-orca-harmony?label=GitHub%20Release" alt="GitHub Release" /></a>
  <img src="https://img.shields.io/badge/license-Apache--2.0%20%2F%20MIT-08C?style=flat" alt="License: Apache-2.0 / MIT" />
  <a href="https://afdian.com/a/floyd4900"><img src="https://img.shields.io/badge/%E7%88%B1%E5%8F%91%E7%94%B5-Afdian-946ce6?style=flat" alt="Sponsor on Afdian" /></a>
</p>

## 下载渠道

| 渠道                                  | 当前版本                                   | 适用人群          | 更新方式 | 入口                                                                                |
| :------------------------------------ | :----------------------------------------- | :---------------- | :------- | :---------------------------------------------------------------------------------- |
| **华为应用市场（AppGallery 正式版）** | `v0.1.38`（以商店为准）                    | 推荐所有用户      | 自动更新 | [打开商店](https://appgallery.huawei.com/app/detail?id=io.github.warecast.nextorca) |
| **应用尝鲜（AppTest 邀测）**          | `v2026.12.6` 已开放（`v2026.12.7` 审核中） | 抢先体验新修复    | 自动更新 | [加入尝鲜](https://appgallery.huawei.com/apptest/7SuxZzbPYOb)                       |
| **GitHub Releases（未签名 `.hap`）**  | `v2026.12.7`                               | 开发者 / 自签安装 | 手动重签 | [Releases](https://github.com/warecast/next-orca-harmony/releases)                  |
| **源码构建（DevEco Studio）**         | `main`                                     | 贡献者            | 本地编译 | [下方构建步骤](#开发者快速开始)                                                     |

- **系统要求**：HarmonyOS `6.0.0(20)`（API 20）及以上；支持手机（Phone）与平板（Tablet），`arm64-v8a`；软件包名 `io.github.warecast.nextorca`。
- **应用尝鲜加入提示**：新版 AppTest 邀测**无需邀请码**；请在华为设备**自带浏览器**中打开上方「加入尝鲜」链接，并确保已安装最新版华为 **AppTest** 客户端。
- **官方商店签名核验**：AppGallery 正式版与邀测版发布证书公钥 SHA-256 指纹为 `CA:E1:FC:15:0D:70:73:95:60:CF:71:4F:B6:7F:F2:E0:95:5D:82:D4:02:EA:D7:E7:AD:EE:02:7A:3D:8F:73:A3`，请优先通过上方官方入口获取。
- **版本记录**：完整中英文变更见 [更新日志](./harmony/CHANGELOG.md)。

---

## 为什么叫 PodPilot

- **Pod**（群组、独立舱体）：对应一个个独立的终端、智能体（Agent）与工作会话；同时“Pod”也带有“鲸群”的含义，保留了项目最初支持 Orca 时的历史渊源。
- **Pilot**（驾驶员、领航员）：代表在手机、平板与折叠屏上远程操控、管理与调度多个工作单元。
- **副标题定位**：使用 `PodPilot — Remote Terminal & Agent Manager` / `远程终端与智能体管理`，明确区分于 Kubernetes Pod，聚焦个人开发者的统一移动端远程工作平台。

---

## 核心功能

- **多协议统一接入**：内置 `Orca` 桌面端、`Herdr`（SSH / `tsnet`）与 `tmux`（`tmux -C` 控制模式）后端，并基于统一协议契约与 `OSC 7501` / `OSC 52` 持续扩展 `Rex` 等后端；统一收件箱与桌面卡片聚合多后端状态，按能力自适应展示界面入口。
- **动态与快捷审批**：按待处理、未读与运行中聚合会话动态，卡片内展开命令或提问详情，支持一键回复与撤销。
- **会话、图表与终端**：支持多主机原生对话、排队消息、沙箱交互图表、Markdown 表格/公式/链接渲染、语音听写、远程终端与 Git 差异查看（结构化会话与交互图表需对应后端支持）。
- **Bot 与群聊**：支持 Bot 群组与多话题切换、跨主机 `@` 提及、成员管理（需 Orca 桌面端支持）以及支线会话直达。
- **工作区、任务与文件**：统一管理多主机工作区（搜索、筛选、新建、克隆目录浏览、归档与排序），支持任务跨标签同步与图片/音频/PDF/代码预览及分享。
- **加密直连与离线队列**：支持局域网直连、内置 `liborca_tsnet.so` 私有组网、SSH 密钥直连（含主机指纹首次确认校验）与中继自动切换，断网时消息本地排队、重连后继续发送，并提供只读离线缓存与用量查询。

## 鸿蒙原生能力

均已在 `harmony/entry/src/main/ets/` 实际接入对应系统 Kit：

| 原生能力                   | 系统 Kit                                                           | 用途                                                                         |
| :------------------------- | :----------------------------------------------------------------- | :--------------------------------------------------------------------------- |
| 界面与本地存储             | `ArkUI` / `ArkData`                                                | 手机单栏与平板分栏自适应、深浅色主题、全局字号调节与离线缓存                 |
| 桌面服务卡片               | `FormKit`                                                          | 2×2 / 2×4 / 4×4 状态与快捷发起桌面卡片，直览活跃状态并一键发起任务或语音输入 |
| 通知与实况窗               | `NotificationKit` / `PushKit` / `LiveViewKit`                      | 本地通知快捷回复、可选离线推送与跨端撤回，及系统实况窗（白名单/审批后可用）  |
| 系统语音听写               | `CoreSpeechKit`                                                    | 输入框内实时语音转文字，音频由系统处理、应用不留存音频文件                   |
| 生物识别应用锁             | `UserAuthenticationKit`                                            | 指纹、面容或锁屏密码保护本地配对凭据                                         |
| 扫码配对                   | `ScanKit`                                                          | 扫描桌面端一次性二维码完成端到端加密配对                                     |
| 握持姿态感知               | `MultimodalAwarenessKit`                                           | 根据左右手握持姿态本地自适应悬浮导航位置                                     |
| 分享、导出、深度链接与诊断 | `ShareKit` / `PDFKit` / `AppLinkingKit` / `PerformanceAnalysisKit` | 系统分享、PDF 导出、应用链接直达与默认关闭的本地诊断日志                     |

---

## 界面预览

以下均为 HarmonyOS 真机开启演示模式脱敏后的清洁截图（`Demo Workstation` / `Build Server #2`，无真实主机或私人 IP）：

### 手机端（`1080×1920`，`9:16`）

|                                                  动态与审批                                                  |                                                     工作区管理                                                     |                                                   会话与终端                                                    |                                                   多通道设备连接                                                    |
| :----------------------------------------------------------------------------------------------------------: | :----------------------------------------------------------------------------------------------------------------: | :-------------------------------------------------------------------------------------------------------------: | :-----------------------------------------------------------------------------------------------------------------: |
| <img src="./docs/assets/store-screenshots/agc-ready/phone/01-feed.jpg" width="190" alt="手机端动态与审批" /> | <img src="./docs/assets/store-screenshots/agc-ready/phone/02-workspaces.jpg" width="190" alt="手机端工作区管理" /> | <img src="./docs/assets/store-screenshots/agc-ready/phone/03-session.jpg" width="190" alt="手机端会话与终端" /> | <img src="./docs/assets/store-screenshots/agc-ready/phone/04-devices.jpg" width="190" alt="手机端多通道设备连接" /> |

<details>
<summary>展开查看平板端横屏分栏预览（<code>3036×2024</code>，<code>3:2</code>）</summary>

|                                                    动态与审批                                                    |                                                      工作区管理                                                      |
| :--------------------------------------------------------------------------------------------------------------: | :------------------------------------------------------------------------------------------------------------------: |
|  <img src="./docs/assets/store-screenshots/agc-ready/tablet/01-feed.jpg" width="380" alt="平板端动态与审批" />   | <img src="./docs/assets/store-screenshots/agc-ready/tablet/02-workspaces.jpg" width="380" alt="平板端工作区管理" />  |
|                                                  **会话与终端**                                                  |                                                  **多通道设备连接**                                                  |
| <img src="./docs/assets/store-screenshots/agc-ready/tablet/03-session.jpg" width="380" alt="平板端会话与终端" /> | <img src="./docs/assets/store-screenshots/agc-ready/tablet/04-devices.jpg" width="380" alt="平板端多通道设备连接" /> |

</details>

<div align="center">

**桌面服务卡片预览（2×2 / 2×4 / 4×4 状态卡片 + 快捷发起卡片，左上角为新版实况窗胶囊）**

<img src="./docs/assets/podpilot-widgets.jpg" width="680" alt="桌面服务卡片与实况窗胶囊预览" />

**系统实况窗展开卡片预览（Live View — 当前处于正式权益申请前调测态，白名单设备可用）**

<img src="./docs/assets/podpilot-liveview.jpg" width="520" alt="系统实况窗预览" />

</div>

---

## 开发者快速开始

### 使用 GitHub Releases 未签名 `.hap`

Release 附件 `entry-default-unsigned.hap` 已内置原生库与前端资源，无需配置 Go / NDK / DevEco Studio：

1. 前往 [Releases](https://github.com/warecast/next-orca-harmony/releases) 下载 `entry-default-unsigned.hap`。
2. 在鸿蒙设备上开启开发者模式与 USB / 无线调试。
3. 使用开源重签名工具（如 `auto-installer` 或 `HapSign`）登录个人华为账号重签名安装（个人调试证书过期后可覆盖重签，数据保留）。

### 从源码构建

1. 安装依赖：
   ```bash
   pnpm install
   ```
2. （可选）交叉编译 `liborca_tsnet.so`（需要 Go 1.27+ 与 DevEco OHOS NDK）：
   ```bash
   ./harmony/tailscale-go/build_ohos.sh
   ```
3. 使用 **DevEco Studio** 打开 `harmony/` 配置个人签名运行，或使用命令行脚本：
   ```bash
   pnpm harmony:dev -- --build-only   # 构建 Debug HAP
   pnpm harmony:dev                  # 构建并安装启动到已连接设备
   ```

---

## 使用说明与已知限制

1. **远程客户端架构**：所有代码执行、终端命令与智能体任务均运行在已配对的个人桌面端或远程主机（Orca / Herdr / tmux 等）上，客户端不内置本地 Shell 或公网大模型推理服务。
2. **权限与隐私**：仅申请 `INTERNET`、`GET_NETWORK_INFO`、`VIBRATE`、`ACCESS_BIOMETRIC`、`PRIVACY_WINDOW`、`DETECT_GESTURE`、`MICROPHONE` 7 项常规权限；诊断日志默认关闭，剪贴板读取使用系统 `PasteButton` 临时授权。
3. **实况窗与后台**：实况窗正式权益尚未开通前，非白名单设备自动回退至本地通知与应用内状态提示；未配置云端推送通道前，应用进程彻底退出后无法离线唤醒。
4. **协议与 WSL**：Bot 群聊、成员管理与交互图表依赖 Orca 桌面端对应协议版本，旧版自动降级；Windows 挂载的 WSL 仅连接已运行发行版，不从移动端冷启动。

---

## 设计哲学与克制边界

PodPilot 坚持把有限的个人维护精力投入到最难、也最耐久的基础能力上：鸿蒙多形态原生体验、加密直连与弱网离线队列，以及桌面卡片/实况窗/语音听写等系统级入口。

- **本地优先，零中央账号**：代码执行与任务状态始终留在你本人的主机上，诊断日志默认关闭，不收集遥测数据。
- **宁缺毋滥**：对仍在快速变化的实验性工作流保持克制，未获桌面端协议支持或未启用可选能力时，界面与权限保持静默不可见。
- **个人与社区共建**：由作者在业余时间借助自动化工具与社区反馈维护；开源代码永久开放自托管，赞助仅作自愿支持。

---

## 赞助支持 / Sponsor

PodPilot 是一项由个人在业余时间维护的开源社区项目。如果它对你有帮助，欢迎请作者喝杯咖啡（详情见 [SPONSOR.md](./SPONSOR.md)）：

- **爱发电（支持微信 / 支付宝）**：<https://afdian.com/a/floyd4900>
- **微信赞赏码**：

<p align="left">
  <img src="docs/assets/wechat-tip-qr.jpg" alt="微信赞赏码" width="220" />
</p>

> **声明**：以上渠道均为**纯自愿打赏**，不对应任何付费功能解锁、商业授权或技术支持 SLA，且不支持退款。

---

## 开源协议、商标与反馈

- **协议与归属**：HarmonyOS 原创客户端源码（`harmony/`）采用 [Apache License 2.0](./harmony/LICENSE)（见 [NOTICE](./NOTICE)）；上游 Orca 桌面与共享协议代码来自 [stablyai/orca](https://github.com/stablyai/orca)，遵循 [MIT License](./LICENSE)（`Copyright (c) 2026 Lovecast Inc.`）；第三方原生组件声明见 [THIRD_PARTY_NOTICES.md](./THIRD_PARTY_NOTICES.md)。
- **品牌与商标边界**：代码开源不包含 `PodPilot` 名称、应用图标及官方商店素材的商标授权，公开发行衍生包请更换名称、图标与包名（详见 [TRADEMARK.md](./TRADEMARK.md)）。
- **安全与协作**：[安全漏洞上报政策](./.github/SECURITY.md) · [更新说明模板](./harmony/RELEASE_NOTES_TEMPLATE.md) · [自托管推送网关指南](./cloud/apps/push/DEPLOY_HARMONY.md)
- **链接与反馈**：[官方网站](https://podpilot.cn) · [隐私政策](https://podpilot.cn/privacy.html) · [用户协议](https://podpilot.cn/terms.html) · [问题反馈 (Issues)](https://github.com/warecast/next-orca-harmony/issues) · [更新日志](./harmony/CHANGELOG.md)
