# PodPilot

**适配 Orca 桌面端的鸿蒙 AI 智能体与终端客户端**  
_HarmonyOS companion for Orca — remote AI agents & terminals_

> **非官方社区声明 / Unofficial Notice**  
> **PodPilot** 是适配 Orca 桌面端的非官方社区鸿蒙（HarmonyOS NEXT）客户端，基于 MIT 协议的开源项目 [`stablyai/orca`](https://github.com/stablyai/orca) 构建，与 Lovecast Inc. / Stably AI 无隶属或官方合作关系。  
> **PodPilot** is an unofficial community HarmonyOS companion client for Orca built on top of [`stablyai/orca`](https://github.com/stablyai/orca) (MIT License) and is not affiliated with or endorsed by Lovecast Inc. / Stably AI.

<p align="left">
  <img src="https://img.shields.io/badge/HarmonyOS-6.0%2B%20(API%2020%2B)-0A59F7?style=flat" alt="HarmonyOS 6.0+ (API 20+)" />
  <img src="https://img.shields.io/badge/license-MIT-08C?style=flat" alt="License: MIT" />
</p>

## 当前分发状态

- **App Test（华为「应用尝鲜」/ AGC 公开邀请测试）**：**仍在申请中**（涉及独立应用名称合规审核调整），**目前尚无免电脑公开安装链接**。
- **当前可用安装路径**：现阶段**仅支持下载 GitHub Releases 预编译 `.hap` 后通过电脑自签名安装**，或自行用 DevEco Studio 从源码编译签名运行。

---

## 核心功能

客户端作为桌面端 Orca 的移动控制终端，目前已覆盖以下核心能力：

- **多设备连接与配对**：支持局域网（LAN）直连、内置 `liborca_tsnet.so`（Tailscale）、Orca Relay 多通道自动切换与连接诊断。
- **工作区与文件浏览**：支持工作区搜索/筛选、新建工作区与文件夹工作区、目录浏览、文件内容预览/复制/分享，以及基础源码管理（Source Control）与桌面任务列表。
- **AI Agent 会话与审批流**：支持查看实时动态（Feed）、Agent 对话、Rich Composer（支持 `@` 引用工作区文件/技能/指令与语音听写）、审批交互及终端会话控制。
- **Bots 与远端能力**：支持 Bot 列表与任务调度查看、MCP/内置浏览器管理等配套功能。
- **移动端适配**：针对 HarmonyOS 手机、折叠屏与平板的双栏布局，以及生物识别锁保护、深浅色主题与中/英文切换。

---

## 应用截图

以下均为 HarmonyOS 6.0 真机实拍（开启内置演示模式脱敏）：

|                     智能体会话列表                      |                        工作区管理                         |
| :-----------------------------------------------------: | :-------------------------------------------------------: |
|   ![智能体会话列表](./docs/assets/podpilot-feed.jpg)    |   ![工作区管理](./docs/assets/podpilot-workspaces.jpg)    |
|                  **分屏 AI 会话详情**                   |                  **多端连接与演示脱敏**                   |
| ![分屏 AI 会话详情](./docs/assets/podpilot-session.jpg) | ![多端连接与演示脱敏](./docs/assets/podpilot-devices.jpg) |

---

## 功能取舍与已知限制

为确保个人开源版本顺利在真机运行并降低社区自签门槛，当前版本在功能与工程上做了以下显式取舍：

1. **分发方式受限（仅自签安装）**  
   HarmonyOS NEXT 要求安装包经过证书与设备 UDID 签名。在 AGC App Test（应用尝鲜）正式获批前，无法一键直装，必须使用电脑端一键重签名工具或 DevEco Studio 个人签名安装；未实名账号调试证书有效期约 **14 天**，实名个人华为账号约 **180 天 ~ 1 年**，过期后需重新签名覆盖安装（数据可保留）。
2. **后台离线推送与系统实况窗降级**  
   自签名分发包未开通华为 AGC Push Kit 与 Live View（实况窗）系统级托管权限，因此在应用被系统彻底冻结或杀进程后**不支持离线推送唤醒**；运行中的状态更新与提醒会自动降级为**应用内实时状态条与本地通知**。
3. **API 20–22 与 API 23+ 视觉特效降级**  
   工程已将最低兼容版本下调至 `6.0.0(20)`（API 20）：在 API 23+ 设备上启用原生沉浸式浮动底栏（`HdsTabs` + `hdsMaterial`），在 API 20–22 设备上自动降级为标准材质模糊底栏，功能与导航行为保持一致。
4. **仅限桌面端伴侣架构（无本地代理运行时）**  
   所有代码执行、AI Agent 运行与终端环境均托管在已配对的桌面端 Orca 主机上，客户端不内置本地 Shell 或仓库服务端。
5. **仅申请普通权限（无受限 ACL 权限）**  
   [module.json5](./harmony/entry/src/main/module.json5) 仅声明网络、振动、生物识别、手势、麦克风等常规权限，**未申请受限 ACL 权限**，以保证社区用户使用个人普通华为账号即可顺利自签名安装。
6. **桌面端协议版本兼容回退**  
   部分较新功能（例如 Bot Items 与多线程对话列表）依赖桌面端 Orca 对应版本协议支持；若连接的桌面端版本不支持，客户端会自动给出明确提示并隐藏对应入口。

---

## 支持设备与系统要求

- **系统版本**：HarmonyOS `6.0.0(20)`（API 20）及以上（基于 API 26 SDK 编译，已做 API 20–22 降级兼容）
- **设备类型**：手机（Phone）、平板 / 折叠屏（Tablet），`arm64-v8a`
- **包名（Bundle Name）**：`io.github.warecast.nextorca`

---

## 安装方式

### 方式一：下载 GitHub Releases 预编译 `.hap` + 一键重签名安装（当前唯一可直接体验方式）

Release 中的 `entry-default-unsigned.hap` 已内置 `liborca_tsnet.so` 与前端资源，**无需配置 Go / NDK / DevEco Studio 编译环境**。

1. 前往本仓库 [Releases](https://github.com/warecast/next-orca-harmony/releases) 下载最新的 `entry-default-unsigned.hap`。
2. 在鸿蒙手机 / 平板上开启 **开发者模式** 与 **USB 调试 / 无线调试**（`设置 → 系统 → 开发者选项`）。
3. 在电脑上使用社区开源的鸿蒙一键签名安装工具（如 `auto-installer` 或 `HapSign`），登录你的**个人华为账号**（建议已完成实名认证），连接设备后选择下载的 `.hap` 一键重签名并安装。

### 方式二：华为「应用尝鲜」/ AGC 公开邀请测试（正在申请中）

> **状态**：**正在申请中**（需完成独立应用名称审核后方能开放公开链接，详见维护者文档 [docs/harmony-agc-apptest-guide.md](./docs/harmony-agc-apptest-guide.md)）。

获批上线后，普通用户将可**免电脑、免开发者模式、免收集 UDID** 直接点击邀请链接安装更新。

### 方式三：开发者从源码构建

若你希望自行修改代码或核验源码构建：

1. **安装根目录前端依赖**（构建时会通过 `harmony/mobile-adapter/generate.mjs` 打包 `mobile/` 与 `src/shared/` 资源）：
   ```bash
   pnpm install
   ```
2. **（可选）交叉编译嵌入式 Tailscale 原生库 `liborca_tsnet.so`**：
   - 需要 **Go 1.27+** 与 **DevEco Studio OHOS NDK**：
   ```bash
   ./harmony/tailscale-go/build_ohos.sh
   ```
3. **构建未签名 `.hap` 或 `.app`**：
   - 方式 A：使用 **DevEco Studio**（26.0.1+）打开 `harmony/` 目录，配置你自己的自动签名后直接 Run 到真机。
   - 方式 B：命令行构建未签名产物：
     ```bash
     export DEVECO_SDK_HOME=/Applications/DevEco-Studio.app/Contents/sdk
     export JAVA_HOME=/Applications/DevEco-Studio.app/Contents/jbr/Contents/Home
     export PATH="$JAVA_HOME/bin:/Applications/DevEco-Studio.app/Contents/tools/node/bin:/Applications/DevEco-Studio.app/Contents/tools/hvigor/bin:$PATH"
     cd harmony
     hvigorw assembleApp --mode project -p product=default -p buildMode=release --no-daemon
     ```
     产物路径：
     - `harmony/entry/build/default/outputs/default/entry-default-unsigned.hap`
     - `harmony/build/outputs/default/harmony-default-unsigned.app`

---

## 开源协议与致谢

- 上游桌面与移动端核心代码由 [stablyai/orca](https://github.com/stablyai/orca) 开源提供，遵循 [MIT License](./LICENSE)（`Copyright (c) 2026 Lovecast Inc.`）。
- 本项目打包分发的二进制产物包含 Tailscale、WireGuard Go、gVisor 等第三方组件，完整版权声明见 [THIRD_PARTY_NOTICES.md](./THIRD_PARTY_NOTICES.md)。
