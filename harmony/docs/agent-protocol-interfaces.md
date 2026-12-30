# Agent-Oriented & Remote Terminal Protocol Interfaces

本文档汇总 PodPilot 已接入与重点跟踪的 **Agent 导向远程终端/编排协议接口**（重点为 **Herdr**、**Rex** 及通用 **OSC 7501 / 7577**、**ACP**、**Paseo**），并与 PodPilot 当前的 `BackendPlugin` / `BackendCapabilities` / `TerminalStreamDriver` 底座一一映射，便于后续驱动实现与接口演进。

> 说明：以下外部协议接口均基于公开规范、OpenRPC/自描述 schema 与仓库实证整理；`harmony/` 保持 Apache-2.0 clean-room 实现，不复制 GPL/AGPL 或闭源客户端代码。未标注“已实证/已实现”的字段在编写驱动前需通过实机或捕获样例二次验证（遵循 [protocol-admission-checklist.md](./protocol-admission-checklist.md)）。

---

## 1. Herdr（`herdr-core` / `hc`）

- **定位**：面向 AI coding agent 的 headless 持久化终端运行时（`herdrdev/herdr-core`），暴露程序化 JSON-RPC 2.0 Socket/Stream API 与 `hc` CLI。
- **传输与连接模式**：
  - 本地：Unix domain socket（macOS/Linux）或命名管道（Windows）。
  - 远程：`ssh <host> hc connect` 将 socket 代理到 stdio。
  - **Plain 模式**：换行分隔 JSON-RPC 2.0（NDJSON）。
  - **Framed 模式**：发送 `hello`（`{"framed": true}`）后切换为基于 credit 流控的多路复用二进制帧：
    `[channel u32 LE][kind u8][len u32 LE][payload]`，支持控制消息与交互式终端二进制流并行传输。
- **自描述契约**：
  - OpenRPC 文档：`hc.openrpc.json`（与冻结基线 `released.openrpc.json` 做向后兼容回归）。
  - 运行时查询：`hc schema` / `herdr api schema --json`。
- **核心 JSON-RPC 方法清单（`events.*` / `terminal.*`）**：

| 方法                               | 作用                                              | PodPilot 现状（`backends/herdr/herdr-client.ets`） |
| ---------------------------------- | ------------------------------------------------- | -------------------------------------------------- |
| `hello`                            | 协商协议版本与 `framed: true` 帧模式              | 已接入（经 `harmony/tailscale-go/` bridge）        |
| `events.subscribe`                 | 返回初始 `seq` + 终端快照，并持续推送状态变更事件 | 已接入                                             |
| `terminal.list`                    | 列出活跃/已完成终端与受管远端主机                 | 已接入                                             |
| `terminal.get`                     | 查询单个终端元数据、状态或快照                    | 未接入（后续按需补充）                             |
| `terminal.run` / `terminal.create` | 启动新终端或后台 agent 任务                       | 已接入 `terminal.run`                              |
| `terminal.attach`                  | 附着到指定终端流（交互 / resume / observer）      | 已接入                                             |
| `terminal.send` / `terminal.input` | 注入输入文本或控制键序列                          | 已接入 `terminal.send`                             |
| `terminal.resize`                  | 调整远端 PTY 行列尺寸并触发重绘                   | 待按需透传                                         |
| `terminal.interrupt`               | 向终端发送中断信号（Ctrl+C）                      | 已接入                                             |
| `terminal.kill`                    | 终止运行中的终端/agent                            | 已接入                                             |
| `terminal.wait`                    | 阻塞等待终端输出匹配、状态变化或完成              | 仅 CLI/自动化场景需要                              |
| `terminal.output`                  | 查询终端输出/历史缓冲                             | 已由 `attach` 流覆盖                               |
| `terminal.screenshot`              | 捕获当前终端屏幕缓冲快照                          | 待评估（弱网重连优化）                             |
| `terminal.put` / `terminal.put_*`  | 分块上传文件/附件到终端上下文                     | 已接入 `terminal.put`                              |

- **错误语义**：标准 JSON-RPC 错误对象，包含错误码、消息与结构化 `kind`/提示（如 `not_found`、`unknown_method`）。
- **状态感知**：依赖 **OSC 7501** 逃逸序列获取 `idle`/`working`/`blocked`/`done`/`error` 状态，取代脆弱的屏幕抓取或厂商私有环境变量。

---

## 2. Rex（Superlogical Rex）

- **定位**：Superlogical（Mitchell Hashimoto 创立）开发的 client-server 持久化终端与多路复用器，基于 `libghostty` 渲染核心，原生面向多设备与 coding agent 工作流。
- **对象层级**：
  - `session`（会话，对应项目/工作组）→ `window`（标签页）→ `block`（窗格，终端 shell 默认 flavor 为 `com.superlogical.terminal.shell`）。
- **双平面 WebSocket 架构**：

```mermaid
flowchart TD
  Client["PodPilot Client"] -->|"WS rex.control.v1"| Ctrl["/api/control"]
  Ctrl -->|"data.connect -> ticket"| Ticket["One-time Ticket"]
  Client -->|"WS HELLO + ticket"| Data["/api/data"]
  Data --> Term["rex.data.terminal.v1 (GHOSTSNP + PTY)"]
  Data --> Bytes["rex.data.bytes.v1 (com.superlogical.fs)"]
```

- **控制面 `/api/control`（子协议 `rex.control.v1`）**：
  - 协议形态：轻量 JSON RPC + 事件推送。
  - 自描述 introspection：HTTP `/api/help` 或 CLI `rex api list`、`rex api describe <method>`（暴露完整 JSON Schema）。
  - 已知核心方法族：
    - 会话与布局：`session.list`、`session.new_window`、`session.attach`、`session.bootstrap`
    - 块操作：`block.close`、`block.method`、`block.event`（支持命名空间方法如 `com.superlogical.terminal.*`）
    - 数据票据：`data.connect` → 返回一次性、短期过期（`expires_in_ms`）的 `ticket`；重复使用或未授权 peer 会被拒绝（原因码 `0x01`）。
- **数据面 `/api/data`**：
  - 连接握手：客户端建立新 WebSocket 后在 `HELLO` 消息中携带单次 `ticket`。
  - **`rex.data.terminal.v1`**：首帧可携带带 CRC 校验的 **`GHOSTSNP`** 二进制终端快照（Ghostty snapshot format v1），随后持续推送实时 PTY 字节流，实现弱网/移动端秒开恢复。
  - **`rex.data.bytes.v1`**：二进制字节流/文件传输通道（支撑 `com.superlogical.fs`、`rex cp` 与类似 `ssh -L` 的 `rex forward`）。
- **CLI 与脚本生态**：
  - 结构化/JSON 输出 CLI：`rex ls`、`rex session inspect`、`rex run --wait`、`rex capture`、`rex forward`、`rex cp`。
  - 配置与扩展：Lua（`init.lua`）。
- **状态与恢复协议**：原生消费 **OSC 7501**（状态）与 **OSC 7577**（崩溃/重启恢复）。
- **PodPilot 接入 `BACKEND_REX` 的前置条件**（当前 `REX_BACKEND_DESCRIPTOR.enabled = false`）：
  1. 在实机或官方测试环境中抓取 `/api/help` 输出确认准确方法签名与鉴权方式（LAN / Tailscale / SSH tunnel）。
  2. 为 `TerminalSurfaceView` / `backends/rex/` 评估 `GHOSTSNP` v1 快照解码或纯 PTY 回退路径。
  3. 复用 `embeddedTailscaleService` 隧道与 `TerminalOscObserver`（OSC 7501/7577/52），无需新建中心云或重复 `tsnet` 生命周期。

---

## 3. 通用 Agent 终端逃逸序列标准

### 3.1 OSC 7501 — Program Status Protocol

- **语法**：`ESC ] 7501 ; key=value : key=value ... ST`（ST 为 `ESC \` 或 `BEL \x07`）。
- **字段清单**：

| 字段            | 取值/格式                                              | 说明                                 |
| --------------- | ------------------------------------------------------ | ------------------------------------ |
| `state`（必填） | `idle`, `working`, `done`, `blocked`, `error`, `clear` | 主生命周期状态；`clear` 用于清除记录 |
| `id`            | 分层路径（如 `build/test`，最多 8 层 / 128B）          | 子任务记录 ID，省略代表根记录        |
| `app`           | 1–32 字符 `[A-Za-z0-9_.+-]`                            | 上报应用名                           |
| `progress`      | `0..100` 整数                                          | 仅在 `working` / `blocked` 状态有效  |
| `kind`          | `permission`, `question`, `auth`                       | 仅在 `blocked` 状态有效              |
| `title`         | Base64 编码 UTF-8（解码后 ≤ 192B）                     | 任务短标题                           |
| `msg`           | Base64 编码 UTF-8（解码后 ≤ 2048B）                    | 单行状态详情，禁止控制字符           |

- **安全上限**：总序列 ≤ 4,096 字节，key ≤ 16 字节，越界或非法 UTF-8 整体丢弃。
- **PodPilot 实证状态**：`harmony/entry/src/main/ets/backends/core/terminal-osc-parse.ts` 已按官方 `:` 分隔符 + Base64 UTF-8 + `app`/`id`/`progress`/`clear` + 4096B 上限实现，并兼容旧 `;` 分隔明文格式。

### 3.2 OSC 7577 — Program Resume Protocol

- **定位**：由 Superlogical/Rex 与 Herdr 联合推进的崩溃/重启自恢复协议。
- **安全握手**：宿主终端启动进程时注入秘密环境变量 `OSC7577_TOKEN`；程序上报包含 `pid`、`time`、Base64 `argv`、`cwd` 以及基于 token 的 HMAC-SHA256 `mac`，防止屏幕打印的不可信日志伪造自动重启命令。正常退出时发送 `clear=1`。
- **PodPilot 实证状态**：`TerminalOscObserver` 已解析并派发 `Osc7577ResumeEvent`（`payload`、`observedAt`）；HMAC 校验与自动恢复调度属于后续按需能力。

### 3.3 OSC 52 — Clipboard

- `ESC ] 52 ; <selection> ; <base64> ST`：PodPilot 在 `osc52-clipboard.ts` 中实现严格 Base64/UTF-8 解码、64 KiB 限制、NUL 拒绝，并忽略 `?` 读取查询。

---

## 4. 其他 Agent 编排协议参考

### 4.1 Agent Client Protocol（ACP）

- **仓库**：`agentclientprotocol/agent-client-protocol`（JSON-RPC 2.0）。
- **核心方法**：
  - 生命周期：`initialize`、`session/new`。
  - 对话回合：`session/prompt`（Client → Agent，阻塞至 stop reason 返回）。
  - 流式通知：`session/update`（Agent → Client，`sessionUpdate` 支持 `user_message_chunk`、`agent_message_chunk`、`agent_thought_chunk`、`tool_call_content_chunk`、`state_update`）。
  - 权限回调：`session/request_permission`（Agent → Client，请求用户批准文件写入/命令执行等高风险操作）。
- **对 PodPilot 的意义**：适合作为未来**非 Orca 结构化对话/审批协议**的统一适配参考（定义抽象 `StructuredChatPort` / `ApprovalPort` 时对齐其事件语义）。

### 4.2 Paseo（`getpaseo/paseo` + `paseo-relay`）

- **定位**：开源自托管多 coding agent 编排 daemon 与跨端客户端（Claude Code / Codex / OpenCode）。
- **核心接口**：
  - Daemon WebSocket：`ws://127.0.0.1:6767/ws`（本地可通过 IPC socket 鉴权）。
  - 分层消息封包：控制帧（`hello`、`ping`、`pong`、tunnel）与会话封包（执行命令、timeline 更新、文件输入）。
  - Relay 路由：`Bearer preimage.v1.<secret>` + `rt-<52 base32>` 路由 ID，控制与 v2 数据双 socket，密码与鉴权信息在 E2EE `hello` 帧内传递。

---

## 5. PodPilot 当前后端与多协议能力映射矩阵

| 协议 / 后端                      | 传输                                | 终端流                       | 拓扑                     | OSC 7501/7577       | 结构化对话/审批               | 离线推送                  | PodPilot 位置                      |
| -------------------------------- | ----------------------------------- | ---------------------------- | ------------------------ | ------------------- | ----------------------------- | ------------------------- | ---------------------------------- |
| **Orca**（已启用）               | LAN / Tailscale / Relay WS          | `OrcaTerminalStreamDriver`   | workspace / pane         | 桌面侧提供          | 是                            | 是（HMS Push）            | `backends/orca/`（含 `services/`） |
| **Herdr (`hc`)**（已启用）       | SSH + `hc connect` Framed RPC       | `HerdrTerminalStreamDriver`  | host / terminal          | 是                  | 否                            | 否（LiveView + 本地通知） | `backends/herdr/`                  |
| **tmux (`-C`)**（已启用）        | SSH + control mode                  | `TmuxTerminalStreamDriver`   | session / window / pane  | 是（含 DCS unwrap） | 否                            | 否（LiveView + 本地通知） | `backends/tmux/`                   |
| **Pure SSH PTY**（已启用）       | SSH + Go `pty` bridge               | `SshPtyTerminalStreamDriver` | host / pty               | 是                  | 否                            | 否（LiveView + 本地通知） | `backends/ssh/`                    |
| **Rex**（预留 `enabled: false`） | WS (`rex.control.v1` + `/api/data`) | 待接入（评估 `GHOSTSNP`）    | session / window / block | 是                  | 否                            | 否（LiveView + 本地通知） | 仅 `REX_BACKEND_DESCRIPTOR`        |
| **ACP**（参考标准）              | JSON-RPC 2.0                        | 可选                         | session                  | —                   | 是（`session/update` + 权限） | 可选                      | 未来抽象端口参考                   |
| **Paseo**（参考协议）            | WS + E2EE relay                     | 可选                         | daemon / workspace       | —                   | 是                            | 可选                      | 未来对照参考                       |

### 后续演进建议（基于上述接口盘点）

1. **Rex 实机 spike**：用 `rex api list` / `rex api describe` 对齐真实 schema，验证 Tailscale 直连 WS 与单次 `ticket` 生命周期，补齐 `GHOSTSNP` v1 快照策略。
2. **Herdr 能力补齐**：按需接入 `terminal.resize`、`terminal.get`、`terminal.screenshot`（提升弱网切换与重连体验）。
3. **非 Orca 结构化对话/审批端口**：以 ACP 的 `session/prompt` / `session/update` / `session/request_permission` 为参照，在 `backends/core/` 设计窄接口，避免把对话和审批 UI 绑死在 `orca-mobile`。
4. **OSC 7577 安全校验**：在本地会话持久化恢复场景下引入 `OSC7577_TOKEN` 与 HMAC-SHA256 校验，杜绝终端输出伪造命令。
