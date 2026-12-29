# HarmonyOS Push Kit 离线推送网关自托管部署指南（Linux + Caddy）

本文档说明如何在自有 **Linux 云服务器 / VPS** 上自托管部署本仓库中的 `cloud/apps/push`，作为 PodPilot（HarmonyOS）离线推送网关（下述示例使用 `https://push.example.com`），并与官方打包版 Orca Desktop 配合使用。

> [!IMPORTANT]
> **默认隐私与安全策略（Strategy A）**：
> - `ORCA_PUSH_HMS_REDACT_CONTENT=true`（默认开启）：服务端丢弃桌面端发来的会话标题与正文，仅按任务状态映射通用中文提示（如「任务等待审批」「研发任务已完成」「PodPilot 推送测试」），仅保留路由所需的 `hostFingerprint` / `worktreeId` / `paneKey` / `agentState`。
> - `ORCA_PUSH_HMS_DAILY_LIMIT_PER_DEVICE=30`（默认开启，按 `Asia/Shanghai` UTC+8 自然日重置，SQLite 持久化）与 `ORCA_PUSH_HMS_DAILY_LIMIT_GLOBAL=10000`（全站日配额熔断）：防止异常刷屏耗尽华为 `WORK` 类别日配额。
> - 本服务支持 **纯 HMS 模式**，无需配置 Apple APNs 或 Google FCM 凭据。
> - 切勿将华为 AGC Service Account 私钥 JSON 或服务器真实公网 IP 提交到公开代码仓库。

---

## 1. 架构与数据流

```text
Orca Desktop (任意网络 / LAN / Tailscale)
  │  设置 ORCA_PUSH_GATEWAY_URL=https://push.example.com
  │  Ed25519 challenge-response 签名认证 (/v1/host/challenge -> /v1/host/session)
  ▼
Linux 云服务器 / VPS (Caddy 443 自动 HTTPS 反向代理 -> 127.0.0.1:8080)
  │  cloud/apps/push (Node 22+ & SQLite, ORCA_PUSH_HMS_REDACT_CONTENT=true)
  │  丢弃明文 title/body，检查持久化设备与全局配额，JWT RS256 换取华为 OAuth Token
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
2. **服务器侧**：
   - 一台具备公网 HTTPS 访问能力的 Linux 服务器（建议 Ubuntu 22.04/24.04，1C1G 及以上即可）。
   - 一个可配置公网 DNS 解析的域名，安全组 / 防火墙仅放行入方向 **TCP 80** 与 **TCP 443**；**不要**对公网开放 `8080` 端口。
3. **DNS 解析**：
   - 在域名 DNS 控制台添加 A 记录，将 `push.example.com` 指向你的服务器公网 IP。

---

## 3. 在 Linux 服务器安装与构建 `cloud/apps/push`

推荐使用 Node.js 22+ LTS + pnpm：

```bash
# 1. 创建专用低权限运行用户与目录
sudo useradd --system --home /opt/orca-push --shell /usr/sbin/nologin orcapush || true
sudo mkdir -p /opt/orca-push /etc/orca-push /var/lib/orca-push
sudo chown -R orcapush:orcapush /opt/orca-push /var/lib/orca-push
sudo chmod 750 /etc/orca-push

# 2. 拉取代码并构建 cloud/apps/push
sudo -u orcapush git clone --depth 1 https://github.com/warecast/next-orca-harmony.git /opt/orca-push/repo
cd /opt/orca-push/repo/cloud
sudo -u orcapush pnpm install --frozen-lockfile
sudo -u orcapush pnpm --filter @orca-cloud/push build
```

---

## 4. 放置华为 Service Account 凭据与环境变量

将从 AGC 下载的 Service Account JSON 上传到 `/etc/orca-push/hms-sa.json`，并严格限制权限：

```bash
sudo install -m 640 -o root -g orcapush /path/to/downloaded-hms-sa.json /etc/orca-push/hms-sa.json
```

创建 `/etc/orca-push/push.env`（权限 `640`，属主 `root:orcapush`）：

```bash
sudo tee /etc/orca-push/push.env >/dev/null <<'EOF'
NODE_ENV=production
ORCA_PUSH_MODE=active
# 仅绑定本机回环地址，防止安全组误开 8080 绕过反代与 X-Forwarded-For 校验
ORCA_PUSH_HOST=127.0.0.1
PORT=8080

# 对外公网 Origin（必须与反代域名一致，且不带尾斜杠）
ORCA_PUSH_PUBLIC_URL=https://push.example.com

# 本地持久化 SQLite 目录（无须额外部署 PostgreSQL）
ORCA_PUSH_DATA_DIR=/var/lib/orca-push

# 下方 Caddy 配置使用 header_up X-Forwarded-For {remote_host} 覆盖头（仅 1 个真实客户端 IP），
# 因此这里必须设为 0（读取最右侧 IP）；若 Caddy 前还有一层可信 CDN/LB 才改为 1。
# 若服务不经反代直连公网，则设为 -1 以忽略 X-Forwarded-For 并使用 socket IP。
ORCA_PUSH_TRUSTED_PROXY_HOPS=0

# 可选：限制允许接入的桌面端 hostFingerprint（逗号分隔）；留空表示开放注册
# ORCA_PUSH_ALLOWED_HOST_FINGERPRINTS=fp1,fp2

# 全局最大注册设备数上限（设为 0 可关闭）
ORCA_PUSH_MAX_TOTAL_DEVICES=10000

# 华为 HMS Push Kit 凭据文件路径（支持直接填绝对路径）
ORCA_PUSH_HMS_SERVICE_ACCOUNT_JSON=/etc/orca-push/hms-sa.json

# 可选：启用 V2-A 跨端通知撤回时填入 AGC App client_id
# ORCA_PUSH_HMS_CLIENT_ID=<your_hms_client_id>

# 华为消息分类：WORK（工作事项提醒）
ORCA_PUSH_HMS_CATEGORY=WORK

# 测试阶段如需使用 AGC 测试消息配额可改为 true；正式放量保持 false
ORCA_PUSH_HMS_TEST_MESSAGE=false

# Strategy A：服务端强制脱敏（默认 true），丢弃明文 title/body
ORCA_PUSH_HMS_REDACT_CONTENT=true

# 单设备每日（UTC+8）Alert 推送上限（默认 30，按 Token 哈希持久化，设为 0 可关闭）
ORCA_PUSH_HMS_DAILY_LIMIT_PER_DEVICE=30

# 全站每日（UTC+8）Alert 推送总量熔断上限（默认 10000，设为 0 可关闭）
ORCA_PUSH_HMS_DAILY_LIMIT_GLOBAL=10000

# 非 Alert 推送（live-view / dismiss / badge）日配额熔断上限（默认 300 / 50000）
ORCA_PUSH_HMS_NON_ALERT_DAILY_LIMIT_PER_DEVICE=300
ORCA_PUSH_HMS_NON_ALERT_DAILY_LIMIT_GLOBAL=50000
EOF
sudo chown root:orcapush /etc/orca-push/push.env
sudo chmod 640 /etc/orca-push/push.env
```

---

## 5. 配置 systemd 服务

创建 `/etc/systemd/system/orca-push.service`：

```ini
[Unit]
Description=HarmonyOS Push Kit Gateway for Orca
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=orcapush
Group=orcapush
WorkingDirectory=/opt/orca-push/repo/cloud/apps/push
EnvironmentFile=/etc/orca-push/push.env
ExecStart=/usr/bin/node /opt/orca-push/repo/cloud/apps/push/dist/index.js
Restart=always
RestartSec=3
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ProtectHome=true
ReadWritePaths=/var/lib/orca-push
ReadOnlyPaths=/etc/orca-push /opt/orca-push

[Install]
WantedBy=multi-user.target
```

启用并检查启动状态：

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now orca-push
sudo systemctl status orca-push --no-pager
curl -fsS http://127.0.0.1:8080/health && echo
curl -fsS http://127.0.0.1:8080/ready && echo
```

---

## 6. 配置 Caddy 自动 HTTPS 反向代理

在 `/etc/caddy/Caddyfile` 中新增站点配置（按需与同机其他站点隔离配置）：

```caddyfile
push.example.com {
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
curl -fsS https://push.example.com/health && echo
curl -fsS https://push.example.com/ready && echo
```

---

## 7. 客户端与桌面端端到端联调

1. **Orca Desktop（官方打包版无需改代码）**：
   - macOS / Linux 终端启动示例：
     ```bash
     ORCA_PUSH_GATEWAY_URL=https://push.example.com open -a Orca
     ```
     或在桌面端启动配置中写入环境变量 `ORCA_PUSH_GATEWAY_URL=https://push.example.com` 并重启 Orca。
2. **HarmonyOS 端（PodPilot）**：
   - 打开 **设置 -> 通知提醒**，开启 **启用通知提醒**。
   - 连接已配对的 Orca 桌面端，确认 `HarmonyOS Push Kit` 状态变为 **离线推送已连接**。
   - 点击 **发送测试推送**，将 PodPilot 切到后台或锁屏，确认收到系统通知「PodPilot 推送测试」。
   - 点击通知栏，确认可拉起 PodPilot 并跳转对应主机/工作区。
   - 点击 **注销远程推送** 或关闭 **启用通知提醒**，确认状态恢复为 **仅端到端直连**。
