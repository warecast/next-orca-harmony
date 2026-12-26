# HarmonyOS Push Kit 离线推送网关部署指南（阿里云 + Caddy）

本文档说明如何在 **阿里云 ECS / 轻量应用服务器** 上部署本仓库中的 `cloud/apps/push` 作为 PodPilot（HarmonyOS）离线推送网关（例如 `https://push.podpilot.cn`），并与官方打包版 Orca Desktop 配合使用。

> [!IMPORTANT]
> **默认隐私与安全策略（Strategy A）**：
> - `ORCA_PUSH_HMS_REDACT_CONTENT=true`（默认开启）：服务端丢弃桌面端发来的会话标题与正文，仅按任务状态映射通用中文提示（如「任务等待审批」「研发任务已完成」「PodPilot 推送测试」），仅保留路由所需的 `hostFingerprint` / `worktreeId` / `paneKey` / `agentState`。
> - `ORCA_PUSH_HMS_DAILY_LIMIT_PER_DEVICE=30`（默认开启，按 `Asia/Shanghai` UTC+8 自然日重置）：防止单设备异常刷屏耗尽华为 `WORK` 类别日配额。
> - 本服务支持 **纯 HMS 模式**，无需配置 Apple APNs 或 Google FCM 凭据。
> - 切勿将华为 AGC Service Account 私钥 JSON、服务器真实公网 IP 或备案信息提交到公开代码仓库。

---

## 1. 架构与数据流

```text
Orca Desktop (任意网络 / LAN / Tailscale)
  │  设置 ORCA_PUSH_GATEWAY_URL=https://push.podpilot.cn
  │  Ed25519 challenge-response 签名认证 (/v1/host/challenge -> /v1/host/session)
  ▼
阿里云 ECS / 轻量应用服务器 (Caddy 443 自动 HTTPS 反向代理 -> 127.0.0.1:8080)
  │  cloud/apps/push (Node 22 + SQLite, ORCA_PUSH_HMS_REDACT_CONTENT=true)
  │  丢弃明文 title/body，检查单设备每日配额，JWT RS256 换取华为 OAuth Token
  ▼
Huawei HMS Push Kit V3 (https://push-api.cloud.huawei.com/v3/<project_id>/messages:send)
  │  push-type: 0, category: WORK, clickAction.data 仅含路由 ID
  ▼
HarmonyOS 设备（PodPilot）
  └─ 点击通知 -> EntryAbility -> 按 hostFingerprint 匹配已配对主机 -> 跳转对应工作区/会话
```

---

## 2. 前置条件

1. **华为 AGC 侧**：
   - 已在 AppGallery Connect 开通 **Push Kit** 与 **工作事项提醒 (`WORK`)** 权益分类。
   - 已在 AGC 项目设置 -> 服务账号 / 凭证处下载 **Service Account JSON**（包含 `project_id`、`sub_account`、`key_id`、`private_key`、`token_uri`）。
2. **阿里云侧**：
   - 一台中国内地地域的阿里云 ECS 或轻量应用服务器（建议 Ubuntu 22.04/24.04，1C1G 及以上即可）。
   - 域名已完成 ICP 备案并可在阿里云云解析 DNS 中添加记录。
   - 安全组 / 防火墙放行入方向 **TCP 80** 与 **TCP 443**（供 Caddy 签发并续期 Let's Encrypt 证书）；**不要** 对公网开放 `8080` 端口。
3. **DNS 解析**：
   - 在阿里云云解析 DNS 添加 A 记录：
     - 主机记录：`push`（对应 `push.podpilot.cn`）
     - 记录类型：`A`
     - 记录值：`<你的阿里云服务器公网 IP>`

---

## 3. 在阿里云服务器安装与构建 `cloud/apps/push`

推荐使用 Node.js 22 LTS + pnpm（与仓库保持一致）：

```bash
# 1. 创建专用低权限运行用户与目录
sudo useradd --system --home /opt/podpilot-push --shell /usr/sbin/nologin podpilot || true
sudo mkdir -p /opt/podpilot-push /etc/podpilot /var/lib/podpilot-push
sudo chown -R podpilot:podpilot /opt/podpilot-push /var/lib/podpilot-push
sudo chmod 750 /etc/podpilot

# 2. 拉取代码并构建 cloud/apps/push（也可在 CI 构建产物后上传）
sudo -u podpilot git clone --depth 1 https://github.com/warecast/next-orca-harmony.git /opt/podpilot-push/repo
cd /opt/podpilot-push/repo/cloud
sudo -u podpilot pnpm install --frozen-lockfile
sudo -u podpilot pnpm --filter @orca-cloud/push build
```

---

## 4. 放置华为 Service Account 凭据与环境变量

将从 AGC 下载的 Service Account JSON 上传到 `/etc/podpilot/hms-sa.json`，并严格限制权限：

```bash
sudo install -m 640 -o root -g podpilot /path/to/downloaded-hms-sa.json /etc/podpilot/hms-sa.json
```

创建 `/etc/podpilot/push.env`（权限 `640`，属主 `root:podpilot`）：

```bash
sudo tee /etc/podpilot/push.env >/dev/null <<'EOF'
NODE_ENV=production
ORCA_PUSH_MODE=active
PORT=8080

# 对外公网 Origin（必须与 Caddy 域名一致，且不带尾斜杠）
ORCA_PUSH_PUBLIC_URL=https://push.podpilot.cn

# 本地持久化 SQLite 目录（无须额外部署 PostgreSQL）
ORCA_PUSH_DATA_DIR=/var/lib/podpilot-push

# Caddy 在本机反代 1 层，设为 1 以正确识别客户端 IP 限流
ORCA_PUSH_TRUSTED_PROXY_HOPS=1

# 华为 HMS Push Kit 凭据文件路径（支持直接填绝对路径）
ORCA_PUSH_HMS_SERVICE_ACCOUNT_JSON=/etc/podpilot/hms-sa.json

# 华为消息分类：WORK（工作事项提醒）
ORCA_PUSH_HMS_CATEGORY=WORK

# 测试阶段如需使用 AGC 测试消息配额可改为 true；正式放量保持 false
ORCA_PUSH_HMS_TEST_MESSAGE=false

# Strategy A：服务端强制脱敏（默认 true），丢弃明文 title/body
ORCA_PUSH_HMS_REDACT_CONTENT=true

# 单设备每日（UTC+8）Alert 推送上限（默认 30，设为 0 可关闭）
ORCA_PUSH_HMS_DAILY_LIMIT_PER_DEVICE=30
EOF
sudo chown root:podpilot /etc/podpilot/push.env
sudo chmod 640 /etc/podpilot/push.env
```

---

## 5. 配置 systemd 服务

创建 `/etc/systemd/system/podpilot-push.service`：

```ini
[Unit]
Description=PodPilot HarmonyOS Push Kit Gateway
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=podpilot
Group=podpilot
WorkingDirectory=/opt/podpilot-push/repo/cloud/apps/push
EnvironmentFile=/etc/podpilot/push.env
ExecStart=/usr/bin/node /opt/podpilot-push/repo/cloud/apps/push/dist/index.js
Restart=always
RestartSec=3
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ProtectHome=true
ReadWritePaths=/var/lib/podpilot-push
ReadOnlyPaths=/etc/podpilot /opt/podpilot-push

[Install]
WantedBy=multi-user.target
```

启用并检查启动状态：

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now podpilot-push
sudo systemctl status podpilot-push --no-pager
curl -fsS http://127.0.0.1:8080/health && echo
curl -fsS http://127.0.0.1:8080/ready && echo
```

---

## 6. 配置 Caddy 自动 HTTPS 反向代理

在 `/etc/caddy/Caddyfile` 中新增 `push.podpilot.cn` 站点（不影响主站 `podpilot.cn` 静态页与 `/.well-known/applinking.json`）：

```caddyfile
push.podpilot.cn {
  encode zstd gzip

  request_body {
    max_size 64KB
  }

  reverse_proxy 127.0.0.1:8080 {
    header_up X-Forwarded-Proto {scheme}
    header_up X-Forwarded-For {remote_host}
  }
}
```

重载 Caddy 并验证公网 HTTPS 连通性：

```bash
sudo caddy validate --config /etc/caddy/Caddyfile
sudo systemctl reload caddy
curl -fsS https://push.podpilot.cn/health && echo
curl -fsS https://push.podpilot.cn/ready && echo
```

---

## 7. 客户端与桌面端端到端联调

1. **Orca Desktop（官方打包版无需改代码）**：
   - macOS / Linux 终端启动示例：
     ```bash
     ORCA_PUSH_GATEWAY_URL=https://push.podpilot.cn open -a Orca
     ```
     或在桌面端启动配置中写入环境变量 `ORCA_PUSH_GATEWAY_URL=https://push.podpilot.cn` 并重启 Orca。
2. **HarmonyOS 端（PodPilot）**：
   - 打开 **设置 -> 通知提醒**，开启 **启用通知提醒**。
   - 连接已配对的 Orca 桌面端，确认 `HarmonyOS Push Kit` 状态变为 **离线推送已连接**。
   - 点击 **发送测试推送**，将 PodPilot 切到后台或锁屏，确认收到系统通知「PodPilot 推送测试」。
   - 点击通知栏，确认可拉起 PodPilot 并跳转对应主机/工作区。
   - 点击 **注销远程推送** 或关闭 **启用通知提醒**，确认状态恢复为 **仅端到端直连**。

---

## 8. 隐私政策补充条款模板（上线托管网关前更新至官网隐私政策）

在公网启用 `https://push.podpilot.cn` 供用户使用前，请在隐私政策页补充如下说明（用户显式开启时生效）：

> **离线推送服务（可选）**：
> - 本功能默认关闭，仅在您手动开启“启用通知提醒”且在 Orca 桌面端主动配置推送网关地址后生效。
> - 启用后，您的桌面端会向推送网关（如 `push.podpilot.cn` 或您自建的网关）提交本机华为 Push Kit Token、主机公钥摘要（`hostFingerprint`）及用于页面跳转的工作区/会话标识符，以便在应用退至后台时经华为推送服务（HMS Push Kit）发送提醒。
> - 默认脱敏模式下，托管推送网关不会保存历史消息，且会在转发前丢弃会话标题与正文内容，仅根据任务状态发送通用提醒（例如“任务等待审批”“研发任务已完成”）。
> - 您可随时在应用内“设置 -> 通知提醒”中点击“注销远程推送”或关闭通知开关，立即删除托管网关上的设备注册记录。
