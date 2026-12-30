# Agent-Oriented & Remote Terminal Protocol Interfaces

本文档汇总 PodPilot 已接入与重点跟踪的 **Agent 导向远程终端/编排协议接口**（重点为 **Herdr**、**Rex** 及通用 **OSC 7501 / 7577**、**ACP**、**Paseo**），其中 **Herdr (`hc 0.1.23`)** 与 **Rex (`1.0.1`)** 已完成实机只读 API 抓取与 schema 校验，并与 PodPilot 当前的 `BackendPlugin` / `BackendCapabilities` / `TerminalStreamDriver` 底座一一映射。

> 说明：`harmony/` 保持 Apache-2.0 clean-room 实现，不复制 GPL/AGPL 或闭源客户端代码；本文档不包含任何真实主机名、IP、凭据或令牌。准入流程见 [protocol-admission-checklist.md](./protocol-admission-checklist.md)。

---

## 1. Herdr（`herdr-core` / `hc 0.1.23` — 实机 OpenRPC 实证）

- **实机验证基线**：`hc 0.1.23` · OpenRPC `1.3.2` · Protocol generation `1` · License `Apache-2.0`（通过 `hc schema` 实抓，共 **35** 个方法，错误结构带稳定 `data.kind`）。
- **传输与连接模式**：
  - 本地 Unix socket / Windows named pipe；远程 `ssh <host> hc connect` 代理 stdio。
  - **Plain 模式**：换行分隔 JSON-RPC 2.0（NDJSON）。
  - **Framed 模式**：发送 `hello`（`{"framed": true}`）后切换为基于 credit 流控的多路复用二进制帧 `[channel u32 LE][kind u8][len u32 LE][payload]`。
- **全部 35 个 JSON-RPC 方法清单**：

| 分组           | 方法（带 `*` 为必填参数）                                                                                    | 作用 / PodPilot 覆盖                                            |
| -------------- | ------------------------------------------------------------------------------------------------------------ | --------------------------------------------------------------- |
| 会话与服务     | `hello(calls_you, core, features, framed, generation)`                                                       | 握手协商与切换 `framed: true`（已接入）                         |
|                | `server.status()` / `server.stop()` / `server.restart(environment)`                                          | 服务状态、停止、保活热重启                                      |
|                | `rpc.discover()`                                                                                             | 返回完整 OpenRPC JSON Schema                                    |
|                | `templates.list()`                                                                                           | 列出预设 agent 角色模板                                         |
| 终端生命周期   | `terminal.run(argv, caller, cwd, ..., line, name, on, size, timeout, wait)`                                  | 启动程序或模板终端（已接入）                                    |
|                | `terminal.list(all, labels)`                                                                                 | 列出活跃/已完成终端（已接入）                                   |
|                | `terminal.get(caller, terminal*)`                                                                            | 查询单个终端 facts（**已补 `herdr-client.ets`**）               |
|                | `terminal.kill(caller, terminal*)`                                                                           | hangup→terminate→kill（已接入）                                 |
|                | `terminal.rm(caller, terminal*)`                                                                             | 删除已结束终端                                                  |
|                | `terminal.keep(keep*, terminal*)`                                                                            | 异常丢失后是否自动恢复 shell                                    |
|                | `terminal.label(labels*, terminal*)`                                                                         | 自由标签 `key=value`                                            |
| 终端流与输入   | `terminal.attach(caller, cols*, display, history, observe, resize_notifications, resumed, rows*, terminal*)` | Framed 原始终端流附着（已接入）                                 |
|                | `terminal.read(caller, lines, terminal*)`                                                                    | 读取当前屏 + 历史文本（**已补 `herdr-client.ets`**）            |
|                | `terminal.send(caller, force, if, terminal*, text*, timeout, wait)`                                          | 粘贴并回车（尊重人类草稿/quiet 窗口；已接入）                   |
|                | `terminal.keys(caller, keys*, terminal*)`                                                                    | 发送命名按键，按当前键盘模式编码（**已补 `herdr-client.ets`**） |
|                | `terminal.interrupt(terminal*, timeout)`                                                                     | 有状态时发 `esc`，否则 `ctrl+c`（已接入）                       |
|                | `terminal.wait(caller, children, output, terminal, timeout)`                                                 | 阻塞等待退出或非 `working` 状态                                 |
| 文件与附件     | `terminal.put(data*, name*, terminal*)`                                                                      | 写入终端同机临时附件目录（已接入）                              |
|                | `terminal.put_begin` / `put_chunk` / `put_finish` / `put_abort`                                              | 跨 core 分块上传附件                                            |
|                | `file.read` / `file.write` / `file.edit`（支持 `on` 跨机）                                                   | 远端原子文件读写与无重叠编辑（上限 8 MB）                       |
| 文档与事件     | `doc.get(name*, on)` / `doc.set(name*, on, value*, version*)`                                                | 乐观锁 JSON 文档存储（≤ 1 MiB）                                 |
|                | `events.subscribe(children_of, docs, labels, terminal)`                                                      | 快照 + 有序事件流 + 15s 心跳 + `missed` 重同步（已接入）        |
| 远端执行与组网 | `machine.exec(argv, cwd, env, input, line, on, timeout)`                                                     | 无终端执行单命令并返回 base64 输出                              |
|                | `machine.add` / `list` / `connect` / `rename` / `rm`                                                         | 多机 SSH 联邦管理                                               |

- **关键观察**：`hc 0.1.23` 已支持 `terminal.read`（弱网/断流文本兜底）、`terminal.keys`（精确键盘模式编码）与 `file.*`/`doc.*`，可直接复用现有 `HerdrBackendPlugin` 渐进接入，无需修改 Go 桥接协议。

---

## 2. Rex（Superlogical Rex `1.0.1` — 实机 API Spike 实证）

- **实机验证基线**：Linux x86_64（用户级 `--user` 安装，无需 `sudo`）· `rex 1.0.1`（commit `fd6318a2a8b1aeb29f554dc25d55aaaa8febbdb0`，`api: revision 31`，支持 `0..31`）。
- **服务运行形态**：
  - `rex server install` 自动注册 `systemd --user` 的 `rex.service` + `rex.socket`（按需激活 + linger 保活）。
  - 监听：`unix:///run/user/<uid>/rex/server.sock`（`peer_credentials`，主入口）与 `login-server.sock`。
  - 默认 `tailscale: disabled`，支持通过 `server.tailscale.enable` / `login` 开启内置 Tailscale，或通过 SSH 转发/远程隧道接入。
- **对象层级**：`session` → `window` → `block`（终端默认 creator 为 `com.superlogical.terminal`）。
- **实抓 API 面（`rex api list`，86+ 控制/扩展方法）**：
  - **`session.*`（38 方法）**：`session.bootstrap`（一次调用完成事件订阅、列出并附着会话，且可批量预签 `data_tickets`）、`session.attach` / `attach_all` / `detach`、`session.list` / `list_blocks` / `list_clients` / `describe_block` / `view`、`session.create` / `destroy` / `move` / `set_label`、`session.new_window` / `close_window` / `move_window` / `transfer_window` / `set_window_label`、`session.new_block` / `new_split` / `float_block` / `detach_block` / `move_block` / `swap_blocks` / `zoom_block` / `resize_pane` / `set_block_label`、`session.own_block` / `disown_block`、`session.focus_*`、`session.new_layer` / `close_layer` / `raise_layer` / `lower_layer` / `resize_layer` / `set_layer_state`、`session.help`。
  - **`block.*` / `data.*` / `client.*` / `hosts.*` / `server.*`**：`block.close` / `event` / `method`、`block_creator.list`、`data.connect`、`client.{action,inspect,key,keymap,list,perform,reply,set_label,set_script,undo_close}`、`hosts.{list,put,remove}`、`focus_history.reverse`、`target.{complete,resolve}`、`help.all`、`server.{status,version,whoami,stop,config_reload}`、`server.pairing.{open,confirm,reject,remove,close}`、`server.tailscale.{enable,disable,login,logout,rename}`。
  - **Block 命名空间方法**：
    - `com.superlogical.terminal.*`：`program_status`（OSC 7501 规范化记录：`app`/`effective_app`/`id`/`kind`/`msg`/`owner`）、`program_resume_records`（OSC 7577 恢复记录 + `trusted`/`rule`/`untrusted_reason` 信任规则审计！）、`download_begin` / `upload_begin`（签发 `rex.data.bytes.v1` 单次票据）、`format`、`input_mode`、`list_dir`、`modes`、`ports`、`process`、`pwd`、`reset`、`resize`、`set_theme`、`size`、`title`、`write`。
    - `com.superlogical.fs.*`、`com.superlogical.tunnel.info`、`com.superlogical.onboarding.*`。
- **关键实证 Schema（`rex api describe`）**：
  - `data.connect(session_id*, block_id*, data_ref_id*, subprotocol)` → `{ ticket, expires_in_ms }`；若指定 `subprotocol`（如 `rex.data.terminal.v1`），票据仅对该子协议生效且单次有效。
  - `session.bootstrap(attach_session_ids, data_tickets)` 显著减少移动端往返 RTT（非常适合弱网重连）。
  - `com.superlogical.terminal.program_resume_records` 明确区分 `trusted` 与 `untrusted_reason`（`wrapped` / `no_rule` / `program_differs` / `flag_not_listed` / `flag_value` / `word_excepted` / `flags_differ` / `extra_argument` / `dir_not_allowed` / `launch_unreadable` / `config_incomplete`），并提示 `env` / `reported_command` 可能含敏感信息，**禁止打日志**。

```mermaid
flowchart TD
  Client["PodPilot Client"] -->|"session.bootstrap + data_tickets"| Ctrl["/api/control (rex.control.v1)"]
  Ctrl -->|"one-time ticket + expires_in_ms"| Data["/api/data"]
  Data --> Term["rex.data.terminal.v1 (GHOSTSNP + PTY)"]
  Data --> Bytes["rex.data.bytes.v1 (upload/download)"]
```

### Rex 6 维准入评估结论（`BACKEND_REX`）

| 维度                | 评估                                                                                  | 结论                                                                                         |
| ------------------- | ------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------- |
| 1. 传输/鉴权/可达性 | Unix socket（SSH 隧道）/ 内置 Tailscale / `server.pairing.*` 配对码                   | **Adapt**（优先走 Go SSH 桥转发或 `embeddedTailscaleService`）                               |
| 2. 会话/窗格拓扑    | `session` → `window` → `block` 清晰完整，`session.bootstrap` 单 RTT 拉齐              | **Adopt**（直接映射 `BackendCapabilities.paneTopology`）                                     |
| 3. Agent 状态语义   | 原生 `program_status`（OSC 7501）+ `program_resume_records`（OSC 7577 含信任审计）    | **Adopt**（与 PodPilot `TerminalOscObserver` 完全同构）                                      |
| 4. 终端流/重绘      | `rex.data.terminal.v1` 含 `GHOSTSNP` v1 二进制快照 + PTY，且有 `terminal.format` 回退 | **Adapt**（MVP 可先走 `format` + PTY，再评估 `GHOSTSNP` 解码）                               |
| 5. 文件/附件/端口   | 原生 `upload_begin` / `download_begin`、`list_dir`、`ports`                           | **Adopt**（后续增强项）                                                                      |
| 6. 许可与边界       | 官方二进制可用户级部署；客户端按公开 schema clean-room 实现                           | **Enabled MVP**（已通过 Go SSH Unix-socket 桥 + `backends/rex/` 接入，保持 `enabled: true`） |

**总判决：`Enabled MVP（已落地 rex.control.v1 + rex.data.terminal.v1 最小闭环）`**。

- **已实证 Wire Layouts（来自 `/llms.txt`）**：
  - Control WS `GET /api/control`（子协议 `rex.control.v1`）：客户端首帧必发 `{"type":"hello","api_revision":31,"client":{"name":"PodPilot","platform":"harmonyos"}}`（`<512B`），服务端回复 `welcome` 后方可发送 `session.bootstrap({"event_scope":"all"})`、`data.connect`、`block.method`（`write` / `resize` / `format`）与 `block.close`。
  - Data WS `GET /api/data`（子协议 `rex.data.terminal.v1`，禁压缩）：首帧发 17B 二进制 `HELLO [0x01, ...16B ticket]`（22 字符 base64url 解码），服务端回 32B `WELCOME [0x81, 16B reconnect_token, 0,0,0, u32le resume_ms, u64le channel_nonce]` 或 2B `REJECT [0x82, reason]`；初始屏通过 `com.superlogical.terminal.format(format='vt', extra_cursor=true, max_bytes=262144)` 回填，`RexTerminalStreamFilter` 剥离 `GHOSTSNP` 快照并解析/剥离带 nonce 校验的 `ESC _ rex1;<nonce>;<json> ESC \` APC 事件。

---

## 3. 通用 Agent 终端逃逸序列标准

### 3.1 OSC 7501 — Program Status Protocol

- **语法**：`ESC ] 7501 ; key=value : key=value ... ST`（ST 为 `ESC \` 或 `BEL \x07`）。
- **字段**：`state`（必填：`idle`/`working`/`done`/`blocked`/`error`/`clear`）、`id`（≤ 128B）、`app`（1–32 字符 `[A-Za-z0-9_.+-]`）、`progress`（`0..100`）、`kind`（`permission`/`question`/`auth`）、`title`（Base64 UTF-8 ≤ 192B）、`msg`（Base64 UTF-8 ≤ 2048B）。总长上限 4,096B。
- **PodPilot 状态**：[terminal-osc-parse.ts](../entry/src/main/ets/backends/core/terminal-osc-parse.ts) 已完整实现（含旧 `;` 分隔明文兼容）。

### 3.2 OSC 7577 — Program Resume Protocol

- **安全模型**：宿主注入秘密环境变量 `OSC7577_TOKEN`；程序上报 `pid`、`time`、Base64 `argv`、`cwd` 与 HMAC-SHA256 `mac`（退出时发 `clear=1`）。
- **PodPilot 状态**：[osc7577-resume-parse.ts](../entry/src/main/ets/backends/core/osc7577-resume-parse.ts) 已新增 `Osc7577ResumeRecord` 与 `parseOsc7577Payload(body, nowMs)`（支持 `:`/`;` 分隔、Base64 UTF-8 `argv`/`cwd`、`clear=1`、4,096B 上限）。HMAC-SHA256 信任校验与自动拉起留作后续安全闭环。

### 3.3 OSC 52 — Clipboard

- `osc52-clipboard.ts` 严格 Base64/UTF-8 解码、64 KiB 上限、拒绝 NUL 与 `?` 读取查询。

---

## 4. 非 Orca 结构化对话与审批协议参考

### 4.1 Agent Client Protocol（ACP）

- JSON-RPC 2.0：`initialize`、`session/new`、`session/prompt`、`session/update`（`user_message_chunk` / `agent_message_chunk` / `agent_thought_chunk` / `tool_call` / `state_update`）、`session/request_permission`。
- **PodPilot 状态**：已在 [structured-agent-port.ts](../entry/src/main/ets/backends/core/structured-agent-port.ts) 落地纯 TS 协议无关窄端口（含 `normalizeStructuredPermissionRequest` 与 `mapStructuredEventToAttention`），供后续 ACP / Paseo / 非 Orca 审批 UI 接入。

### 4.2 Paseo（`getpaseo/paseo` + `paseo-relay`）

- Daemon WS（`ws://127.0.0.1:6767/ws`）+ 控制/会话封包 + `Bearer preimage.v1.<secret>` / `rt-<52 base32>` E2EE Relay 双 socket。

---

## 5. PodPilot 当前能力映射矩阵

| 协议 / 后端             | 传输                                                             | 终端流                       | 拓扑                     | OSC 7501/7577               | 结构化对话/审批            | 离线推送                  | 状态 / 位置                                            |
| ----------------------- | ---------------------------------------------------------------- | ---------------------------- | ------------------------ | --------------------------- | -------------------------- | ------------------------- | ------------------------------------------------------ |
| **Orca**                | LAN / Tailscale / Relay WS                                       | `OrcaTerminalStreamDriver`   | workspace / pane         | 桌面侧提供                  | 是                         | 是（HMS Push）            | 已启用 `backends/orca/`（含 15 个 `services/`）        |
| **Herdr (`hc 0.1.23`)** | SSH + `hc connect` Framed RPC                                    | `HerdrTerminalStreamDriver`  | host / terminal          | 是                          | 否                         | 否（LiveView + 本地通知） | 已启用 `backends/herdr/`（已接入 `get`/`read`/`keys`） |
| **tmux (`-C`)**         | SSH + control mode                                               | `TmuxTerminalStreamDriver`   | session / window / pane  | 是（含 DCS unwrap）         | 否                         | 否（LiveView + 本地通知） | 已启用 `backends/tmux/`                                |
| **Pure SSH PTY**        | SSH + Go `pty` bridge                                            | `SshPtyTerminalStreamDriver` | host / pty               | 是                          | 否                         | 否（LiveView + 本地通知） | 已启用 `backends/ssh/`                                 |
| **Rex (`1.0.1`)**       | SSH Unix-socket + WS (`rex.control.v1` / `rex.data.terminal.v1`) | `RexTerminalStreamDriver`    | session / window / block | 是（`TerminalOscObserver`） | 否                         | 否（LiveView + 本地通知） | 已启用 `backends/rex/`（MVP，无 Ghostty WASM）         |
| **ACP**                 | JSON-RPC 2.0                                                     | 可选                         | session                  | —                           | 窄端口已定义               | 可选                      | `backends/core/structured-agent-port.ts`               |
| **Paseo**               | WS + E2EE relay                                                  | 可选                         | daemon / workspace       | —                           | 参考 `StructuredAgentPort` | 可选                      | 规划参考                                               |

---

## 6. PodPilot 功能模块与上游协议适配规范

PodPilot 不再全量追平 `stablyai/orca` 移动端 UI，而是围绕自身核心功能抽象窄端口，通过能力位（`BackendCapabilities`）驱动界面自适应与上游协议兼容。

### 6.1 功能模块 ↔ 上游协议映射矩阵

| PodPilot 功能模块                            | 抽象端口 / 数据契约                                                              | Orca 上游协议                               | Herdr (`hc 0.1.23`)                                        | Rex (`1.0.1`)                                                         | tmux / Pure SSH                    | 未来协议（ACP / Paseo）                             |
| -------------------------------------------- | -------------------------------------------------------------------------------- | ------------------------------------------- | ---------------------------------------------------------- | --------------------------------------------------------------------- | ---------------------------------- | --------------------------------------------------- |
| **主机发现与传输**                           | `BackendPluginCore` + 共享 Go SSH 桥 / `tsnet`                                   | LAN / Tailscale / Relay E2EE WS             | SSH + `hc connect` Framed JSON-RPC                         | SSH Unix-socket + `rex.control.v1` WS                                 | SSH + `tmux -C` / SSH PTY          | JSON-RPC stdio/WS / Paseo E2EE Relay                |
| **动态 / 收件箱 / 通知 / 实况窗 / 桌面卡片** | `UnifiedInboxItem` + `BackendAttentionEvent` + `notification-content-builder.ts` | `notifications.subscribe` + Feed / HMS Push | `events.subscribe` + OSC 7501                              | `session.bootstrap` + `program_status`（OSC 7501）                    | DCS unwrap OSC 7501 / PTY OSC 7501 | ACP `session/update` + `state_update`               |
| **交互终端与剪贴板/恢复**                    | `TerminalStreamDriver` + `TerminalOscObserver`（OSC 7501/7577/52）               | Orca Terminal RPC                           | `terminal.attach` / `send` / `keys` / `read` / `interrupt` | `rex.data.terminal.v1` + `terminal.format` + `program_resume_records` | `tmux -C` pane 流 / PTY 原始流     | 可选终端通道                                        |
| **结构化对话与审批/提问**                    | `StructuredAgentPort`（端口已定义，待接 UI）                                     | Orca Native Chat + Approval RPC             | 暂缺（走终端交互）                                         | 暂缺（走终端交互）                                                    | 暂缺                               | ACP `session/prompt` + `session/request_permission` |
| **工作区文件与 Diff**                        | `WorkspaceFilePort`（规划中）                                                    | Orca Workspace / Files / Git RPC            | `file.read` / `file.write` / `file.edit`                   | `list_dir` + `com.superlogical.fs.*`                                  | 可选 SFTP / 命令                   | 文件资源 RPC                                        |
| **终端附件与传输**                           | `TerminalAttachmentPort`（规划中）                                               | Orca Attachment Upload                      | `terminal.put` / `put_begin..finish`                       | `upload_begin` / `download_begin`（`rex.data.bytes.v1`）              | 可选 SFTP                          | 附件 RPC                                            |

### 6.2 四级选择性上游同步规则（`stablyai/orca`）

1. **Tier A — 必跟（Orca 兼容底线）**：只跟影响新版 Orca 桌面端连通性的协议变更——握手/E2EE、RPC `reply-readers`、Push/Notification payload 契约、终端按键与输入编码修复、`harmony/mobile-adapter/` ABI 校验。
2. **Tier B — 择优抽取（反哺通用底座）**：从上游 `agent-session` / `terminal` 中筛选协议无关改进（如输入归属防冲突、错误分级文案、Markdown 与沙箱安全修复），下沉到 `harmony/` 通用层供全部后端复用。
3. **Tier C — 显式跳过（不再追踪）**：Orca 专属 UI 重构、账户/订阅/用量卡片、React Native 组件重构及 Tab 膨胀。
4. **Tier D — 协议文档驱动接入（非 Orca 优先）**：新增外部协议统一按 [protocol-admission-checklist.md](./protocol-admission-checklist.md) 完成 6 维只读 Spike → 实现窄端口 Adapter → 补齐编解码与架构边界回归。

### 6.3 后续窄端口收口路线

- **P1**：将 `FeedActionCard` 审批与 `SessionScreen` 结构化对话接入 `StructuredAgentPort`（先由 `OrcaBackendStore` 实现该端口验证零回归，再接入 ACP / Paseo）。
- **P2**：抽象 `WorkspaceFilePort` 与 `TerminalAttachmentPort`，优先打通 Herdr `file.*` / `terminal.put` 与 Rex `list_dir` / `upload_begin`。
- **P3**：为上游差异对比脚本增加 Tier A/B/C 分类过滤规则，避免每次面对大规模无关 UI 差异。
