# 任务队列

> 任务进度的唯一权威，会话结束时更新。状态：`TODO / IN_PROGRESS / BLOCKED / DONE / DEFERRED`。用户可见的功能与缺陷跟踪以 GitHub issues 为准，本表只跟踪 Agent 工程任务；两个体系各自独立，不互相复制条目。

| Id | 任务 | 状态 | 说明 / 入口 |
| --- | --- | --- | --- |
| T-001 | Agent 工程治理体系落地 | DONE | PR #142 已合并（main `ea7a2fe`，squash）；PR CI 全绿，main 上 Release 运行成功且 build/finalize 跳过（release-please 正确忽略纯 `docs:` 提交），Pages 已部署。 |
| T-002 | Android Verified 实机证据（v0.5.22+） | BLOCKED | 缺真实保留账号设备；解锁条件：用户提供设备日志。按 `archive/docs/agent-tasks/session-recovery/STATUS.md` 顶部要求补验。 |
| T-003 | Original Incident Verified 证据 | BLOCKED | 原始故障链的保留账号复验；解锁条件同 T-002。 |
| T-004 | 回归目录 Partial 项补证据 | DEFERRED | R1 / R3 / R7 / R17 / R22 / R23 及 `docs/regressions/README.md` 的设备证据清单；随相关功能开发顺带补，不单独立项。 |
| T-005 | VitePress 文档站迁移试点 | DONE | 迁移经 `3b202a5` 合并，PR #144（`8d8cb60`）修复截图布局，Pages 已上线；纯 `docs:` 提交未触发客户端发布。 |
| T-006 | 文档站系统优化 | DONE | PR #145 已合并（main `00eed67`，merge commit）；CI 全绿（docs/Analyze and test/branch-contract，release 正确 skipping），Pages 部署成功（run 41201701264），实站验收通过：新侧边栏分组、`/en/` 直达 200、新译页 200、meta description 上线、旧 vendor 404。 |
| T-007 | 认证文档恢复事务节精简 | DONE | PR #146 已合并；zh/en 两侧精简为现行摘要（保留实机验收警示、保守判证规则、诊断导出、状态映射，细节指向 REG-021 与归档），Pages run 41202427693 部署，实站标题已更新。 |
| T-008 | 文档站信息架构重构（帮助中心/开发者文档） | DONE | PR #147 已合并：docs/help 与 docs/en/help 各 6 个帮助页（以 app_strings 真实 UI 文案为写作依据），authentication/networking 用户内容迁出（单一权威），侧边栏双区、首页「我想……」任务表，现有路径零变动；download 页真实 v0.7.0 JSON 重放同步。CI 全绿（release 正确 skipping），Pages run 41204239255 部署，实站验收：12 个 /help/ 页 200、旧页 200、首页双区与下载页新链接在线。 |
| T-011 | 画廊链接识别与搜索按钮回归 | DONE | PR #152 已合并；本地 L1、旧代码失败回归及三平台候选 CI 通过，见 [REG-027](../docs/regressions/027-gallery-link-search.md)。 |
| T-012 | 作者查询不再局限关注列表 | DONE | PR #152 已合并，PR #153 版本 CI 与三平台候选通过；精确查询范围和账号证据边界见 [REG-028](../docs/regressions/028-global-user-lookup.md)。 |
| T-013 | 搜索修复 0.7.1 发布与核验 | DONE | PR #153 与正式发布运行成功；三平台资产、digest、元数据及中英文线上下载页已核验，见 [REG-028](../docs/regressions/028-global-user-lookup.md)。 |
| T-014 | 搜索历史扩容与列表交互优化 | DONE | 本地 Code Verified；658 测试、旧代码 9 项失败与原生渲染证据见 [REG-029](../docs/regressions/029-search-history-list.md)。用户已恢复发布授权，交付跟进见 T-015。 |
| T-015 | 搜索历史与标签记录 0.7.2 发布 | IN_PROGRESS | 用户已恢复发版部署授权；按 notes-first 跟进 PR、CI、正式资产与线上下载页。 |
| T-016 | Android 第三方登录白屏与 OAuth/Web Session 衔接回归 | IN_PROGRESS | [#156](https://github.com/redtidev1918/DAViewer/issues/156) 保留 Google 登录可能返回 403 的提示。普通账号不能替代 Google 真机验收，另验同账号推荐和重启。见 [REG-030](../docs/regressions/030-android-social-login-web-session-handoff.md)。 |
| T-017 | App 更新说明优先读取 main 上的对应版本 | DONE | PR #162 已合并并随 0.7.4 发布。验证证据见 [HANDOFF](HANDOFF.md)。 |
| T-018 | Windows 系统代理下打开登录页 | DONE | 报告人确认 v0.7.5 在原环境通过，#164 已关闭。见 [REG-031](../docs/regressions/031-windows-login.md#reporter-retest)。 |
| T-019 | Windows 授权结果返回原窗口 | DONE | 报告人确认 v0.7.5 内嵌回调后原窗口能加载推荐，#165 已关闭。此次未出现外部协议确认框。见 [REG-031](../docs/regressions/031-windows-login.md#reporter-retest)。 |
| T-020 | Windows 登录修复与 0.7.5 发布 | DONE | [Release Verified](../docs/regressions/031-windows-login.md#release-0-7-5)。原报告环境复测见 T-018 和 T-019。 |

| T-021 | Windows 视频播放与初始化失败恢复 | IN_PROGRESS | [#169](https://github.com/redtidev1918/DAViewer/issues/169)、PR [#170](https://github.com/redtidev1918/DAViewer/pull/170)、PR [#171](https://github.com/redtidev1918/DAViewer/pull/171)。`v0.7.6+245` 已 [Release Verified](../docs/regressions/032-windows-video-playback.md#release-0-7-6)（发布运行 `51242721844`、三平台资产与线上下载页均已核验）。候选 `915d881` 已通过替代 SFW 视频（`SendMeOnMyWay-Map-Part-2-1038862813`）后台实机播放与进度推进验收；原报告作品缺链接无法复测，未测音频输出，保持 #169 和 #156 开放等待报告人复测反馈。见 [REG-032](../docs/regressions/032-windows-video-playback.md)。 |

| T-022 | 作品详情纵向滚动后视频重新加载 | IN_PROGRESS | 已用 Widget 回归覆盖同一控制器、进度、暂停/播放状态与离屏移除后的释放；候选 Android 实机待验。见 [HANDOFF](HANDOFF.md)。 |

| T-023 | 作品详情内链接优先走站内路由 | IN_PROGRESS | 支持已有站内路由的地址在 App 内打开；外链及未支持网页保留浏览器。Android 原入口待验。见 [HANDOFF](HANDOFF.md)。 |

| T-024 | 发布 0.7.9 并核验下载 | DONE | 正式发布、三平台文件校验和及双语下载页均已验证；T-022、T-023 的 Android 实机仍待验。见 [HANDOFF](HANDOFF.md)。 |

| T-025 | 账号不匹配时恢复首页推荐 | IN_PROGRESS | 网页登录明确提示两边账号并允许重新选择；同账号回归和 Android 实机证据见 [REG-030](../docs/regressions/030-android-social-login-web-session-handoff.md#android-account-mismatch-after-cookie-expiry)。 |
| T-026 | Google 重登后首页首刷凭据竞态 | BLOCKED | v0.7.11 已交付修复；仅剩 Android 真机登录后停留首页的复验。见 [REG-033](../docs/regressions/033-home-first-page-credential-rotation.md)。 |

## 更新规则

- 新任务先入表再动手；`BLOCKED` 必须写原因与解锁条件。
- `DONE` 需要证据（PR、release、测试日志链接）；证据不足只能保持 `IN_PROGRESS`。
- 已归档的大任务不回填本表（完整历史在 `archive/docs/agent-tasks/`）。

| T-009 | SDK candidate 信任边界及 Dependabot CI 恢复 | IN_PROGRESS | scripts/test-sdk-trust.py；远端 CI 待验收 |

| DOC-CI-20261101 | docsite setup-node 模板同步 | IN_PROGRESS | 本地文档三项验证通过；远程 PR CI 待验收 |
