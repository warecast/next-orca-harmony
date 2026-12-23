<p align="left">
  <img src="./harmony/entry/src/main/resources/base/media/startIcon.png" alt="PodPilot" width="88" height="88" />
</p>

# PodPilot

**适配 Orca 桌面端的鸿蒙 AI 智能体与终端客户端**  
_HarmonyOS companion for Orca — remote AI agents & terminals_

> **非官方社区声明 / Unofficial Notice**  
> **PodPilot** 是适配 Orca 桌面端的非官方社区鸿蒙（HarmonyOS NEXT）客户端，基于 MIT 协议的开源项目 [`stablyai/orca`](https://github.com/stablyai/orca) 构建，与 Lovecast Inc. / Stably AI 无隶属或官方合作关系。  
> **PodPilot** is an unofficial community HarmonyOS companion client for Orca built on top of [`stablyai/orca`](https://github.com/stablyai/orca) (MIT License) and is not affiliated with or endorsed by Lovecast Inc. / Stably AI.

<p align="left">
  <img src="https://img.shields.io/badge/HarmonyOS-6.0%2B%20(API%2020%2B)-0A59F7?style=flat" alt="HarmonyOS 6.0+ (API 20+)" />
  <a href="https://appgallery.huawei.com/apptest/join/0d6f218a7181e09e89ffe31cd392c7ee"><img src="https://img.shields.io/badge/App%20Test-v0.1.35%20%E5%B7%B2%E5%BC%80%E6%94%BE-07C160?style=flat" alt="App Test v0.1.35 已开放" /></a>
  <img src="https://img.shields.io/badge/license-MIT-08C?style=flat" alt="License: MIT" />
  <a href="https://afdian.com/a/floyd4900"><img src="https://img.shields.io/badge/%E7%88%B1%E5%8F%91%E7%94%B5-Afdian-946ce6?style=flat" alt="Sponsor on Afdian" /></a>
</p>

## 当前分发状态

- **App Test（应用尝鲜）**：**`v0.1.35` 已开放测试**（`v0.1.36` 已发布 GitHub Release 并提交 AppTest 审核，最新可安装版本以 AppTest 客户端为准）。测试链接：[`https://appgallery.huawei.com/apptest/join/0d6f218a7181e09e89ffe31cd392c7ee`](https://appgallery.huawei.com/apptest/join/0d6f218a7181e09e89ffe31cd392c7ee)
- **其他渠道**：可在 [GitHub Releases](https://github.com/warecast/next-orca-harmony/releases) 下载 `.hap` 自行重签名安装，或使用 DevEco Studio 源码编译；版本变更见 [更新日志](./harmony/CHANGELOG.md)。

---

## 核心功能

- **动态与审批**：按待处理、未读和运行中聚合 Agent 与 Bot 动态；支持在卡片内展开命令或提问详情、复用未受影响待办行并快捷回复。
- **对话、图表与终端**：支持 Antigravity / Claude / Codex / Gemini 原生对话、会话代理切换、排队消息、`::orca-visual` 沙箱交互图表、Markdown 表格/公式/链接渲染、语音听写、远程终端与 Git 差异查看（含未暂存符号链接目标路径）。
- **Bot 与群聊**：支持 Bot 群组与多话题切换、跨主机 `@` 提及、Telegram / Discord / 飞书成员管理（需桌面端支持）及 Bot 二级会话直达；群聊历史输入稳定且支持游标退避重读。
- **工作区、任务与文件**：统一管理多主机工作区（自动滚动定位、搜索/筛选/新建/克隆/归档）、任务跨标签同步与项目排序，以及图片/音频/PDF/Markdown/代码预览与分享。
- **连接、离线与用量**：支持局域网直连、内置 `liborca_tsnet.so` 组网与 Relay 自动切换，支持经桌面端中继访问 SSH / WSL（提供只读离线缓存与可关闭的离线中继提示），并展示各主机账号配额与余额。
- **系统集成与外观**：提供 4×4 桌面服务卡片、本地通知快捷回复、系统实况窗（白名单或正式上架设备可用）、手机/平板分栏、深浅色主题、全局字号与缩放及指纹/面容锁。

---

## 应用截图

以下均为 HarmonyOS 6.0 真机实拍（已开启内置演示模式脱敏）：

> 更多双端演示模式脱敏商店截图位于 `docs/assets/store-screenshots/`（如 [手机端](./docs/assets/store-screenshots/phone/01-feed.jpg) / [平板端](./docs/assets/store-screenshots/tablet/01-feed.jpg)）。

|                     智能体会话列表                      |                        工作区管理                         |
| :-----------------------------------------------------: | :-------------------------------------------------------: |
|   ![智能体会话列表](./docs/assets/podpilot-feed.jpg)    |   ![工作区管理](./docs/assets/podpilot-workspaces.jpg)    |
|                  **分屏 AI 会话详情**                   |                  **多端连接与演示脱敏**                   |
| ![分屏 AI 会话详情](./docs/assets/podpilot-session.jpg) | ![多端连接与演示脱敏](./docs/assets/podpilot-devices.jpg) |

<div align="center">

**系统实况窗（Live View）**

![系统实况窗](./docs/assets/podpilot-liveview.jpg)

</div>

---

## 使用说明与已知限制

1. **分发与签名**：[App Test 邀请测试](https://appgallery.huawei.com/apptest/join/0d6f218a7181e09e89ffe31cd392c7ee)支持应用市场/AppTest 自动更新；使用 GitHub Releases 未签名 `.hap` 自行重签名时，个人调试证书存在有效期限制（未实名约 14 天，实名约 180 天~1 年，过期重签覆盖安装可保留数据）。
2. **实况窗与后台**：正式上架前，仅 AGC 调测白名单设备可触发系统实况窗，其余设备自动回退本地通知与应用内状态提示；未开通系统级 Push 前，应用被彻底清理后无法离线唤醒。
3. **伴侣架构**：所有代码执行、AI 智能体与终端均运行在已配对桌面端 Orca 主机上，客户端不内置本地 Shell 或模型运行时。
4. **权限与隐私**：仅申请网络、振动、生物识别、麦克风等 6 项常规权限，诊断日志默认关闭（Opt-in），剪贴板读取使用系统 `PasteButton` 临时授权。
5. **协议与 WSL**：Bot 群聊、成员管理、`::orca-visual` 等能力依赖桌面端对应协议支持，旧版会自动降级；Windows 桌面端挂载的 WSL 仅允许连接运行中或自动休眠的发行版，不从移动端冷启动。

---

## 支持设备与系统要求

- **系统版本**：HarmonyOS `6.0.0(20)`（API 20）及以上
- **设备类型**：手机（Phone）、平板（Tablet），`arm64-v8a`
- **包名（Bundle Name）**：`io.github.warecast.nextorca`

---

## 安装方式

### 方式一：华为「应用尝鲜」/ AGC 邀请测试（推荐，已开放）

> **状态**：**`v0.1.35` 已开放测试**（`v0.1.36` 已提交 AppTest 审核），最新可安装版本以华为 AppTest 客户端显示为准<br>
> **测试链接**：[`https://appgallery.huawei.com/apptest/join/0d6f218a7181e09e89ffe31cd392c7ee`](https://appgallery.huawei.com/apptest/join/0d6f218a7181e09e89ffe31cd392c7ee)

1. 在鸿蒙手机 / 平板 **自带系统浏览器** 中打开上方邀请测试链接（首次参与按提示通过华为应用市场安装 **AppTest** 客户端）。
2. 点击 **开始测试（Start test）** 后在 AppTest 客户端下载安装（后续新测试版支持自动升级）。

### 方式二：下载 GitHub Releases 预编译 `.hap` + 一键重签名安装（备选）

Release 中的 `entry-default-unsigned.hap` 已内置原生库与前端资源，**无需配置 Go / NDK / DevEco Studio 编译环境**。

1. 前往本仓库 [Releases](https://github.com/warecast/next-orca-harmony/releases) 下载最新的 `entry-default-unsigned.hap`。
2. 在鸿蒙设备上开启 **开发者模式** 与 **USB 调试 / 无线调试**（`设置 → 系统 → 开发者选项`）。
3. 在电脑上使用开源重签名工具（如 `auto-installer` 或 `HapSign`）登录个人华为账号，选择下载的 `.hap` 重签名并安装。

### 方式三：开发者从源码构建

1. **安装依赖**：
   ```bash
   pnpm install
   ```
2. **（可选）交叉编译 `liborca_tsnet.so`**（需要 Go 1.27+ 与 DevEco OHOS NDK）：
   ```bash
   ./harmony/tailscale-go/build_ohos.sh
   ```
3. **编译运行 / 打包**：
   - 方式 A：使用 **DevEco Studio** 打开 `harmony/` 目录，配置个人签名后运行到真机。
   - 方式 B：使用根目录脚本构建与安装：
     ```bash
     pnpm harmony:dev -- --build-only   # 构建 Debug HAP
     pnpm harmony:dev                  # 构建并安装启动到已连接设备
     ```

---

## 赞助支持 / Sponsor

PodPilot 是一项由个人在业余时间持续维护的开源社区项目。如果它对你有帮助，欢迎请作者喝杯咖啡（详情见 [SPONSOR.md](./SPONSOR.md)）：

- **爱发电（支持微信 / 支付宝）**：<https://afdian.com/a/floyd4900>
- **微信赞赏码**：

<p align="left">
  <img src="docs/assets/wechat-tip-qr.jpg" alt="微信赞赏码" width="220" />
</p>

> **声明**：以上渠道均为**纯自愿打赏**，不对应任何付费功能解锁、商业授权或技术支持 SLA，且不支持退款。

---

## 开源协议与致谢

- 上游桌面与移动端核心代码由 [stablyai/orca](https://github.com/stablyai/orca) 开源提供，遵循 [MIT License](./LICENSE)（`Copyright (c) 2026 Lovecast Inc.`）。
- 本项目打包分发的二进制产物包含 Tailscale、WireGuard Go、gVisor 等第三方组件，完整版权声明见 [THIRD_PARTY_NOTICES.md](./THIRD_PARTY_NOTICES.md)。
