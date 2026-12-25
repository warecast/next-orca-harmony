# PodPilot 移动端开发、测试与发布流程

本文档定义 `PodPilot`（HarmonyOS，`io.github.warecast.nextorca`）从日常开发到应用市场正式版的四阶段工程流程，以及公开开源仓库与维护者本地私有资产的边界。

## 一、四阶段生命周期

```mermaid
flowchart TD
    A["1. 开发与 PR 门禁"] --> B["2. 真机回归矩阵"]
    B --> C["3. 邀测发布 (AppTest + GitHub Release)"]
    C --> D["4. 应用市场转正 / 热修复"]
```

### 1. 开发与 PR 门禁

- **最小改动**：改动 UI 文案时同步 `harmony/i18n/locales/` 并运行 `node harmony/i18n/generate-i18n.mjs`，校验 `node harmony/i18n/generate-i18n.mjs --check`。
- **本地门禁**：提交前在仓库根目录运行 `pnpm check:changed`（覆盖格式化、lint、README 本地链接与变更检查）与 `pnpm harmony:regression`（覆盖适配器、终端与输入栏关键逻辑）。
- **CI 校验**：PR 合入 `main` 前须通过 `.github/workflows/harmony-ci.yml`。
- **边界守卫**：确保未误将 `harmony/.sign/`、`docs/legal/`、`docs/agc-local/` 或签名凭证纳入 Git 暂存区或跟踪列表。

### 2. 真机回归矩阵

每次影响布局、导航、会话或连接的改动，发布前应按设备形态完成验证：

| 形态                         | 重点检查项                                           |
| :--------------------------- | :--------------------------------------------------- |
| **手机（Phone，竖屏）**      | 单栏导航、底栏切换、键盘避让、长标题换行与输入栏操作 |
| **平板（Tablet，全屏横屏）** | 左右分栏比例、侧栏折叠恢复、对话列表与会话窗格联动   |
| **悬浮窗 / 分屏小窗**        | 窗口动态缩放、断点切换不崩溃、操作按钮不裁切遮挡     |

- 可使用仓库脚本或 DevEco Studio 执行 `device-qa.mjs` 冒烟，并重点回归以下不变量：
  - **冷启动与隐私**：首次安装启动无重复弹窗，诊断日志默认关闭，隐私政策与用户协议可在「设置 → 关于」正常打开。
  - **断网与离线队列**：断开桌面端或切换网络时提示清晰，消息本地排队并在重连后继续发送。
  - **多通道连接**：局域网直连、私有组网与中继切换不串号、不泄露真实凭据。

### 3. 邀测发布（AppTest + GitHub Release）

1. **编写用户视角更新日志**：按 [`harmony/RELEASE_NOTES_TEMPLATE.md`](../harmony/RELEASE_NOTES_TEMPLATE.md) 在 `harmony/CHANGELOG.md` 顶部补充新版本（纯文本、中英 1:1、首条中文 ≤ 20 字、各 ≤ 500 字，不含反引号、加粗、PR 号、内部实现词或禁用词）。
2. **递增版本与生成元数据**：更新 `harmony/AppScope/app.json5` 中的 `versionName` 与 `versionCode`，运行 `node harmony/mobile-adapter/generate.mjs` 同步生成版本与更新说明文件。
3. **离线模拟与 README 同步**：
   - 运行 `pnpm harmony:beta --sync-readme` 更新 `README.md` 下载渠道矩阵与 AppTest 徽章；
   - 提交后运行 `pnpm harmony:beta --simulate`（自动触发更新日志合规校验、README 锚点校验与 `public-boundary-guard` 公开仓库边界校验）。
4. **并发发布**：获得发版授权后运行 `pnpm harmony:beta --publish`，自动构建未签名 `.hap` 与本地签名 `.app`，并发发布 GitHub Release 与 AppTest 邀请测试。
5. **反馈分流**：通过 GitHub Issues 与 AppTest 用户反馈收集问题，优先在邀测线修复验证。

### 4. 应用市场转正与热修复

- **只转正已验证的邀测版本**：基于稳定的 AppTest 版本在 AGC 正式上架记录中点击 **升级** 创建新版本草稿，严禁跳过邀测直接把未验证改动推向全网。
- **提审前核验清单**：
  - 权限与声明：`harmony/entry/src/main/module.json5` 仅保留 6 项常规运行权限，无多余后台模式。
  - 合规信息：APP 备案号仅存放在本地忽略文件 `harmony/.sign/release/icp-filing.txt`（或 `HARMONY_APP_ICP_FILING` 环境变量），构建期注入「设置 → 关于」，绝不写入公开 Git 仓库；无重复首启隐私弹窗，诊断日志保持默认关闭。
  - 商店素材：文案与截图不含第三方设备品牌名（演示主机使用 `Demo Workstation`）、极限词或调试标识。
  - 预检通过：在 AGC 执行 `智能预检` 确认无阻断错误后再提交审核。
- **上线后收尾**：新正式版 `已上架` 后，及时在 AGC 停止或清理低于该版本号的旧 AppTest 活跃版本，避免用户回退到过期测试包。
- **热修复与回滚**：若正式版出现严重回归，立即从已发布标签切出最小修复分支，递增 `versionCode` 经邀测快速验证后走正式升级；必要时在 AGC 暂停分发或回退说明。

---

## 二、公开开源仓库与本地私有资产边界

| 分类                     | 目录 / 文件                                                                                          |  是否入库  | 说明                                             |
| :----------------------- | :--------------------------------------------------------------------------------------------------- | :--------: | :----------------------------------------------- |
| **源码与公开配置**       | `harmony/`（除 `.sign/`、构建产物）                                                                  |     ✅     | 客户端源码、i18n、脚本与 `module.json5`          |
| **公开文档与商店基础图** | `README.md`、`docs/harmony-dev-test-release-workflow.md`、`docs/assets/store-screenshots/agc-ready/` |     ✅     | 面向开源用户与贡献者的文档及已脱敏截图           |
| **签名与密钥凭证**       | `harmony/.sign/`、`*.p12`、`*.storepass`、`*.p7b`、`*.csr`                                           | ❌（严禁） | 本地签名资产，仅做维护者离线加密备份             |
| **法律与备案私稿**       | `docs/legal/`                                                                                        | ❌（严禁） | 备案站点源码、`.well-known/`、审核自测文档与模板 |
| **AGC 专属素材**         | `docs/agc-local/`、`docs/assets/store-screenshots/agc-framed/`、`docs/assets/*-entitlement-spec.*`   | ❌（严禁） | 商店套板图、实况窗等开放能力申请效果图           |

> `harmony/scripts/public-boundary-guard.mjs` 已接入 `harmony:beta` 与 `harmony:release`，若发现上述私有路径被跟踪或暂存将直接阻断发版。
