# 工程状态

> 当前工程状态的摘要快照，每次重要任务结束或发布后更新。任务进度的权威是 [TASKS.md](TASKS.md)；CI、Release、PR 的平台事实以 GitHub 为准，本文件不复制它们。

- 更新时间：2026-12-10（Android 登录回调与网页会话交接）
- 当前版本与活动分支：manifest `0.7.2`，`codex/android-google-login-handoff`，基线与远端 `main` 均为 `46938a1`。
- 开发阶段：常规开发；Android 第三方登录与 Web Session 衔接存在新的实机回归调查，见 [T-016](TASKS.md) 与 [REG-030](../docs/regressions/030-android-social-login-web-session-handoff.md)。
- 依赖：DAKit 已发布版本与既有 SDK 联合验证基线沿用历史记录；本次未检查依赖升级。

## 开放事项

- **T-016 / REG-030：Android 第三方登录白屏与 OAuth/Web Session 衔接。** 独立候选恢复了 Android 导航事件及 Google 弹窗交接。最新真机尝试在 DeviantArt `signin_social` 接口收到 HTTP 403，尚未到达 DAViewer OAuth 回调。候选的首次登录验收未通过，[发布门禁](../docs/release-gate.md)仍未满足。版本历史与验收记录见 [REG-030](../docs/regressions/030-android-social-login-web-session-handoff.md)。
- `Android Verified`（v0.5.22+ 实机回归）与 `Original Incident Verified` 仍为 PENDING：缺少对应原始保留账号设备证据，见 `docs/agent-tasks/session-recovery/STATUS.md`。
- 回归目录中 `Partial` 条目与其他「Evidence still required」项目待补证据（`docs/regressions/README.md`）。

## 当前工作

- 搜索历史与标签记录 0.7.2 发布跟进仍见 [T-015](TASKS.md)；本次未核验其当前 CI/Release 状态。
- Android 登录修复及验收见 [T-016](TASKS.md)、[REG-030](../docs/regressions/030-android-social-login-web-session-handoff.md)。

## 更新纪律

- 只记录可核实的事实并注明来源；不把计划写成已完成，不把测试通过写成实机验证。
- 发布后按 `.agents/skills/release/SKILL.md` 第 6 步回填本文件。
- 与 [HANDOFF.md](HANDOFF.md) 分工：本文件管跨会话状态，HANDOFF 管单次会话交接。
