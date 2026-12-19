# 工程状态

> 当前工程状态的摘要快照，每次重要任务结束或发布后更新。任务进度的权威是 [TASKS.md](TASKS.md)；CI、Release、PR 的平台事实以 GitHub 为准，本文件不复制它们。

- 更新时间：2026-12-19（Windows 与 Android 登录候选）
- 当前版本：`0.7.4`。更新说明修复及发布核验见 [HANDOFF](HANDOFF.md)。
- 开发阶段：常规开发；Android 第三方登录与 Web Session 衔接存在新的实机回归调查，见 [T-016](TASKS.md) 与 [REG-030](../docs/regressions/030-android-social-login-web-session-handoff.md)。
- 依赖：DAKit 已发布版本与既有 SDK 联合验证基线沿用历史记录；本次未检查依赖升级。

## 开放事项

- **T-016 / REG-030：Android 第三方登录白屏与 OAuth/Web Session 衔接。** 独立候选恢复了 Android 导航事件及 Google 弹窗交接，实机仍停在 DeviantArt 第三方登录的 HTTP 403。0.7.3 发布说明披露了该问题，完整 Android 登录与会话恢复验收仍待完成。版本历史与验收记录见 [REG-030](../docs/regressions/030-android-social-login-web-session-handoff.md)。
- `Android Verified`（v0.5.22+ 实机回归）与 `Original Incident Verified` 仍为 PENDING：缺少对应原始保留账号设备证据，见 `docs/agent-tasks/session-recovery/STATUS.md`。
- 回归目录中 `Partial` 条目与其他「Evidence still required」项目待补证据（`docs/regressions/README.md`）。

## 当前工作

- Windows 系统代理下登录表单已显示，Google 弹窗关闭后仍停在表单。权限请求和退出阶段的两次崩溃已分别定位，退出修复通过隔离窗口复测。浏览器授权和会话验收见 [T-018 / T-019](TASKS.md) 和 [REG-031](../docs/regressions/031-windows-login.md)。
- 搜索历史与标签记录 0.7.2 发布跟进仍见 [T-015](TASKS.md)；本次未核验其当前 CI/Release 状态。
- Android 独立候选增加系统浏览器授权和网页补验，当前未连接设备。见 [T-016](TASKS.md)、[REG-030](../docs/regressions/030-android-social-login-web-session-handoff.md)。

## 更新纪律

- 只记录可核实的事实并注明来源；不把计划写成已完成，不把测试通过写成实机验证。
- 发布后按 `.agents/skills/release/SKILL.md` 第 6 步回填本文件。
- 与 [HANDOFF.md](HANDOFF.md) 分工：本文件管跨会话状态，HANDOFF 管单次会话交接。
