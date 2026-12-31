# 工程状态

> 当前工程状态的摘要快照，每次重要任务结束或发布后更新。任务进度的权威是 [TASKS.md](TASKS.md)；CI、Release、PR 的平台事实以 GitHub 为准，本文件不复制它们。

- 更新时间：2026-12-31（v0.7.11 已发布，首页首刷修复待 Android 复验）
- 当前版本：[`0.7.11+3004`](https://github.com/redtidev1918/DAViewer/releases/tag/v0.7.11)。
- 开发阶段：常规开发；Android 第三方登录与 Web Session 衔接存在新的实机回归调查，见 [T-016](TASKS.md) 与 [REG-030](../docs/regressions/030-android-social-login-web-session-handoff.md)。
- 已移除 SDK 联测覆盖，应用从 pub.dev 解析 [dakit_api 1.2.1](https://pub.dev/packages/dakit_api/versions/1.2.1)。联合 CI 固定到组件标签对应提交，过程见 [T-020](TASKS.md) 和 [REG-031](../docs/regressions/031-windows-login.md#published-sdk)。

## 开放事项

- **T-026 / REG-033：Google 重登后首页首刷。** v0.7.10 实机确认 Google 登录通过；首批推荐因凭据变化丢弃，切页返回后恢复。修复已随 v0.7.11 发布，仍待 Android 复验，不能代表 Facebook 或原报告人的设备已通过。

- **T-016 / REG-030：Android 第三方登录白屏与 OAuth/Web Session 衔接。** 独立候选恢复了 Android 导航事件及 Google 弹窗交接，实机仍停在 DeviantArt 第三方登录的 HTTP 403。0.7.3 发布说明披露了该问题，完整 Android 登录与会话恢复验收仍待完成。版本历史与验收记录见 [REG-030](../docs/regressions/030-android-social-login-web-session-handoff.md)。
- `Android Verified`（v0.5.22+ 实机回归）与 `Original Incident Verified` 仍为 PENDING：缺少对应原始保留账号设备证据，见 `archive/docs/agent-tasks/session-recovery/STATUS.md`。
- 回归目录中 `Partial` 条目与其他「Evidence still required」项目待补证据（`docs/regressions/README.md`）。

## 当前工作

- Windows 0.7.5 已通过原报告环境复测。见 [T-018 / T-019](TASKS.md) 和 [REG-031](../docs/regressions/031-windows-login.md#reporter-retest)。
- 搜索历史与标签记录 0.7.2 发布跟进仍见 [T-015](TASKS.md)；本次未核验其当前 CI/Release 状态。
- Android 已连接独立候选测试设备。普通账号与 Google 登录分别验收，见 [T-016](TASKS.md)、[REG-030](../docs/regressions/030-android-social-login-web-session-handoff.md)。

## 更新纪律

- 只记录可核实的事实并注明来源；不把计划写成已完成，不把测试通过写成实机验证。
- 发布后按 `.agents/skills/release/SKILL.md` 第 6 步回填本文件。
- 与 [HANDOFF.md](HANDOFF.md) 分工：本文件管跨会话状态，HANDOFF 管单次会话交接。
