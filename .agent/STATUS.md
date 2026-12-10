# 工程状态

> 当前工程状态的摘要快照，每次重要任务结束或发布后更新。任务进度的权威是 [TASKS.md](TASKS.md)；CI、Release、PR 的平台事实以 GitHub 为准，本文件不复制它们。

- 更新时间：2026-12-10（Android 登录回归证据归档）
- 当前版本与活动分支：本次没有重新核验，不在此更新旧快照中的版本/分支判断。
- 开发阶段：常规开发；Android 第三方登录与 Web Session 衔接存在新的实机回归调查，见 [T-016](TASKS.md) 与 [REG-030](../docs/regressions/030-android-social-login-web-session-handoff.md)。
- 依赖：DAKit 已发布版本与既有 SDK 联合验证基线沿用历史记录；本次未检查依赖升级。

## 开放事项

- **T-016 / REG-030：Android 第三方登录白屏与 OAuth/Web Session 衔接。** 用户已明确白屏发生在 Google 账号选择和授权完成、返回 DeviantArt 页面时。Issue #156 另报告 `/oauth2/authorize` 的 `ERR_CONNECTION_CLOSED`；2026-12-10 日志证明 callback/token 成功、返回 `/` 后未记录 verified identity/CSRF，重新进入 WebView 后才恢复。callback 多钩子处理与重复首页导航是待验证的源码风险，不是已确认根因。根因、修复和设备验收未完成。
- `Android Verified`（v0.5.22+ 实机回归）与 `Original Incident Verified` 仍为 PENDING：缺少对应原始保留账号设备证据，见 `docs/agent-tasks/session-recovery/STATUS.md`。
- 回归目录中 `Partial` 条目与其他「Evidence still required」项目待补证据（`docs/regressions/README.md`）。

## 当前工作

- 搜索历史与标签记录 0.7.2 发布跟进仍见 [T-015](TASKS.md)；本次未核验其当前 CI/Release 状态。
- Android 登录问题调查见 [T-016](TASKS.md)、[REG-030](../docs/regressions/030-android-social-login-web-session-handoff.md)；本次只更新文档，没有改动客户端代码。

## 更新纪律

- 只记录可核实的事实并注明来源；不把计划写成已完成，不把测试通过写成实机验证。
- 发布后按 `.agents/skills/release/SKILL.md` 第 6 步回填本文件。
- 与 [HANDOFF.md](HANDOFF.md) 分工：本文件管跨会话状态，HANDOFF 管单次会话交接。
