# 会话交接

> 每次 Coding Agent 会话结束时在顶部追加一节，只记本会话发生的事实与下一步入口。跨会话状态在 [STATUS.md](STATUS.md)，任务在 [TASKS.md](TASKS.md)。

### 2026-12-10 App 更新说明兜底优先读取 main

- `codex/update-notes-main-fallback` 的未提交改动涉及更新检查源码、定向测试、TASKS 和本交接。GitHub API 无可用正文时，先读取 main 上与已发布版本匹配的文件，缺失时继续读取标签快照和历史汇总。线上样本确认 0.7.3 的 main 正文已更新，标签快照仍含旧文案。
- 旧实现用线上样本复现读到旧文案。修复后格式、Flutter analyze、17 项定向测试及带 0.7.3 版本参数的 665 项全量测试通过。未执行 CI、安装或发布。后续从该工作分支进入。已核对 `v0.7.3` 标签对象及 Issue #156 开放状态。

### 2026-12-10 DAViewer 0.7.3 发布

- 发布说明 PR #159 先合并，版本 PR #158 同步到最新 main 后三平台检查通过并合并。正式发布、校验和与线上下载页证据见 [REG-030](../docs/regressions/030-android-social-login-web-session-handoff.md#073-release-verification)。
- 发布说明披露 Google 验证后可能遇到 HTTP 403，Issue #156 保持开放。本次发布未执行正式包真机登录、Cookie 持久化、个性化 Feed、强制停止后的会话恢复或同机 Chrome 对照。后续实机入口见 [T-016](TASKS.md)。

### 2026-12-10 Android Google 弹窗交接与版本回溯

- `codex/android-google-login-handoff` 的 `8a5133e` 为已安装的独立候选源码。格式、analyze、232 项定向测试和 665 项全量测试通过。APK 元数据、控制器与弹窗回归、真机路径及版本考证见 [REG-030](../docs/regressions/030-android-social-login-web-session-handoff.md#native-popup-candidate-and-deviantart-social-sign-in-rejection)。
- 真机上 Google 弹窗回传后关闭，DeviantArt 的 `signin_social` XHR 返回 HTTP 403。下一步入口是同一手机及网络上的 Chrome 对照，确认范围后再完成 OAuth、Web Session、Cookie、个性化 Feed 和强制停止后会话恢复验收。Chrome 对照、完整真机验收、CI 和正式发布验收均未执行。Issue #156 保持 Open。
- REG-030、TASKS、STATUS 和 HANDOFF 的变更仅补充证据。候选行为使用 `8a5133e`。当前登录真机路径未通过 [发布门禁](../docs/release-gate.md)，可推送分支供复核，正式发布仍阻塞。

### 2026-12-10 Android 登录回调所有权与 Web Session 交接修复

- 分支 `codex/android-google-login-handoff`，以远端 `main` 的 `46938a1` 为基线。分支变更与基线失败证据见 [REG-030](../docs/regressions/030-android-social-login-web-session-handoff.md)。
- Flutter 格式门禁、analyze、231 项定向测试和 664 项全量测试通过。旧基线独立复现错误事务抢占和一次回调触发三次首页加载。
- 独立 ARM64 Debug APK 已安装。补齐缺失的 Java 插件注册类后，r2 进入 Google 授权，但用户确认返回时白屏。Android 插件的创建事件和导航事件使用同一个原生控制器的不同 Dart 包装对象，r2 因比较外层对象而丢弃真实事件。基线复现、修复和候选元数据见 [REG-030 候选与设备记录](../docs/regressions/030-android-social-login-web-session-handoff.md#android-candidate-and-device-evidence)。Original Incident Verified、CI 和正式发布验收未执行。Issue #156 保持 Open。

### 2026-12-10 Android Google 登录白屏位置进一步确认

- 用户明确白屏阶段：Google 账号选择与授权已经完成；返回 DeviantArt 页面时，Android WebView 显示白屏。不是 Google 账号选择器本身白屏。
- 对照 2026-12-10 日志：OAuth callback 已验证、token exchange 与 secure save 成功，随后应用导航回 DeviantArt `/`；日志有 `load stop path=/` 和 `challenge check passed`，但用户手动关闭登录页前没有 `verified_identity` / CSRF / Web Session report 证据。此前 observer deadline 早于 callback。
- 新的源码审计方向：`_handlePossibleOAuthCallback` 被 `shouldOverrideUrlLoading`、`onLoadStart`、`onUpdateVisitedHistory` 多处调用，每次命中都会 `addCallback` 并再次 `loadUrl('/')`；但 `WebViewOAuthBridge.addCallback` 本身没有去重。需验证是否产生重复 callback/home navigation，并捕获返回首页时真实 DOM/截图/主框架错误。该点是代码级风险候选，不是已确认根因。
- 已将白屏阶段和 callback 导航候选补入 [REG-030](../docs/regressions/030-android-social-login-web-session-handoff.md)。下一步先围绕“callback 是否重复处理、返回的 DeviantArt 首页是否真正渲染、observer 是否重新采样”做定向审计和回归测试，不再把问题描述为 Google 页面加载失败。

### 2026-12-10 Android Google 登录白屏与 OAuth/Web Session 衔接回归

- 用户实机反馈：Android 端 Google 第三方登录可复现白屏，并指出还有其他登录细节问题；本次未声称白屏根因已确定。
- 新证据：Issue #156 的 Android 0.7.2 报告包含 Google/DeviantArt 重定向链、反复 `page_uninitialized`、缺失 CSRF，随后出现 `ERR_CONNECTION_CLOSED`（DeviantArt `/oauth2/authorize`）的补充说明。该错误是导航/网络失败，不等同于 OAuth 主动取消。
- 用户上传的 2026-12-10 脱敏日志另显示：一次 PKCE callback 校验、token exchange、OAuth 安全保存和 `whoami=200` 均成功；首次登录页 Web Session 仍 unverified 且 `no_persisted_cookies`，Feed 请求因 `web.session.unavailable` 被阻止。后续再次进入 WebView 后 `verified_identity`、CSRF、7-cookie snapshot、healthy 和 24 条 Feed 均出现；第一次 Feed 传输因 `credentials_changed` 被丢弃，手动刷新后接受。
- 文档：新增 [REG-030](../docs/regressions/030-android-social-login-web-session-handoff.md)，更新回归目录与 T-016。只记录证据、未确认假设和验收门禁；没有代码修复、自动化测试、CI、候选包或发布验收。
- 下一步：优先补 Android WebView 主框架网络错误诊断（脱敏、区分主框架/子资源），再审计 Google 页面白屏、observer deadline 与 OAuth callback 的交错、最终页面重采样、Cookie 持久化和同账号 Feed 请求采纳。保留 Issue #156 Open。

