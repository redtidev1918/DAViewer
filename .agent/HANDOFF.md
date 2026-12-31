# 会话交接

> 每次 Coding Agent 会话结束时在顶部追加一节，只记本会话发生的事实与下一步入口。跨会话状态在 [STATUS.md](STATUS.md)，任务在 [TASKS.md](TASKS.md)。


### 2026-12-31｜DAViewer 0.7.11 发布与核验

- 已发布首页首刷修复；构建、回读和未验项记录在 [REG-033](../docs/regressions/033-home-first-page-credential-rotation.md#release-verification)。

### 2026-12-31｜Google 重登后的推荐首页首刷

- v0.7.10 Android 回执确认 Google 回调、账号载入和网页同账号验证完成。第一次推荐请求在 Cookie 变化后被拒，切回首页才加载成功；这是登录之后的独立问题。
- 首页仅在仍是同一账号、同一会话的第一批推荐请求中，用现有验证链确认新 Cookie，再发一次。不提交旧页面，不重放分页，不放宽账号隔离，重试预算不变。DAKit 发布版和协议均未改。
- 旧源码的首刷回归如实失败；修补后 73 项定向测试通过。未在 Android 复跑新版，未复测 Facebook，也未替原报告人验收。下一步按 [REG-033](../docs/regressions/033-home-first-page-credential-rotation.md) 在真机登录后停在首页观察。

### 2026-12-31｜账号选择和推荐自动刷新

- 原 Android 日志显示 OAuth 仍有效，Google 返回的网页身份通过采样，但被宿主的同账号校验挡下。首页有发请求，拒绝跨账号会话是正确的；问题在于登录页只等超时，没有提供可恢复的账号选择。现可继续原账号、明确退出并换号、或稍后处理。同账号验证仍自动结束登录。
- 推荐请求现在保留等待中收到的会话恢复信号。可见且停在顶部附近的推荐页会刷新过期内容；切走、正在滚动、内容还新时不刷新。没有改 DAKit 依赖、外部协议或 OAuth 的身份校验。
- 主机测试在旧代码复现三处回归：不显示选择、丢失恢复通知、切回可见推荐页仍不刷新。当前机器未连接 Android，不把主机测试当作真机验收。入口见 [T-025](TASKS.md) 与 [REG-030](../docs/regressions/030-android-social-login-web-session-handoff.md#android-account-mismatch-after-cookie-expiry)。

### 2026-12-30｜DAViewer 0.7.9 发布与核验

- 作品详情的滚动续播与站内链接修复见 [#191](https://github.com/redtidev1918/DAViewer/pull/191)。先合双语说明 [#192](https://github.com/redtidev1918/DAViewer/pull/192)，再合版本 [#193](https://github.com/redtidev1918/DAViewer/pull/193)。正式产物源码为 `159eadd61d02a9cd1a8fd6bdd486986d45d94472`，DAKit 沿用 pub.dev 发布版本：`dakit_api 1.2.1`、`dakit_core 2.0.0`、`dakit_flutter 1.1.0`、`dakit_web 0.3.1`。
- **Release Verified**：[正式构建 52625923113](https://github.com/redtidev1918/DAViewer/actions/runs/52625923113) 三平台与发布检查成功。[v0.7.9](https://github.com/redtidev1918/DAViewer/releases/tag/v0.7.9) 非草稿、非预发行；APK、Windows ZIP、macOS 未签名预览 ZIP 已实际下载，其 SHA-256 与发布清单和元数据一致。线上[中文](https://redtidev1918.github.io/DAViewer/download)与[英文](https://redtidev1918.github.io/DAViewer/en/download)均回读到新版及三平台链接。
- 旧 0.7.7 历史发布 PR #175 曾阻塞版本生成，已按 ReleaseGraph 历史豁免流程完成确认，未移动旧 tag 或改动旧安装包。两项修复的 Android 真机及原生 WebView2 回归仍待，不能用自动化或发布成功代替。

### 2026-12-30｜作品描述与日志链接优先站内打开

- 作品详情的富文本点击曾无条件调用系统浏览器。现在用作品页面解析相对地址，复用已有作品 / 作者 / 画廊主页路由；官网尚无对应站内路由的页面和普通外链继续由浏览器处理。显式「在浏览器中打开」入口保持原样。
- 点入下一件作品会让两层详情暂时共存。原先在 `initState` 写全局作者提示触发 Riverpod 生命周期错误，也可能让旧作品的请求读到另一位作者。改成按作品 ID 绑定提示，路由移除时释放；每个请求在异步工作前记录自己的作者。无 DAKit 或网络协议变更。
- Widget 回归从真实富文本点击，验证打开作品和画廊、返回原详情及外链回退；另有测试覆盖作者提示不串用、同作品多路由和释放幂等。格式检查、静态分析、全量 713 项测试通过。未推送、未发布，Android 原入口及设备系统浏览器仍待实测。

### 2026-12-30｜作品详情滚出视频后返回

- 在独立源码副本以 `e604263` 为基线。作品详情的纵向 `ListView` 会回收移出视口的媒体子树，播放中的控制器因此在返回时被替换。只在含可播视频的 `MediaViewer` 请求保活，覆盖移动端和桌面共用布局；新 URL、离开详情页和后台规则沿用原逻辑。未更改 DAKit、协议、重试策略或发布配置。
- 新增播放中和暂停时的滚动回归。旧代码的播放中用例因返回时控制器不同而失败；修复后两个用例均通过，验证控制器身份、进度、播放状态、初始化次数和永久移除后的释放。
- 验证范围：Flutter 3.47.1 / Dart 3.13.1；格式检查、静态分析及全量 711 项测试通过（含播放和桌面视频 18 项）。原报告 Android 实机、原生 WebView2 未复测，未打 APK、未推送、未发布。下一步在 Android 用同一作品播放、滑到画面完全离屏、滑回，确认无重新加载或进度归零，并检查离开详情后不再播放。

### 2026-12-23 DAViewer 0.7.6 发布与核验

- PR [#170](https://github.com/redtidev1918/DAViewer/pull/170)（含双语 `.github/release-notes/0.7.6.md` 与候选验收记录）全绿后 squash 合并（`1042707`）；`release-please` 版本 PR [#171](https://github.com/redtidev1918/DAViewer/pull/171)（`0.7.6+245`）全绿后 squash 合并（`638e4a7`）。沿用已发布 DAKit 依赖（`dakit_api 1.2.1`、`dakit_core 2.0.0`、`dakit_web 0.3.1`、`dakit_flutter 1.1.0`）。
- **Release Verified**。发布运行 [51242721844](https://github.com/redtidev1918/DAViewer/actions/runs/51242721844) 首次 `macos-latest` 因 runner 排队超时取消（`15m01s`，`steps: []`），重跑失败任务后全绿并发布 [`v0.7.6`](https://github.com/redtidev1918/DAViewer/releases/tag/v0.7.6)。5 项资产齐全，三平台包 SHA-256 与 `SHA256SUMS`、`RELEASE-METADATA.json` 一致；`Update download page`（`51248229051`）与 `Deploy docs to Pages`（`51248260489`）成功，线上中英文 `/download` 与 `/en/download` 均已显示 `v0.7.6` 及全部三个资产链接。详见 [REG-032](../docs/regressions/032-windows-video-playback.md#release-0-7-6)。
- 未验证项与边界：正式发布的 Windows ZIP 未另行本地运行（实机播放证据来自同代码的 `915d881` 候选包与替代公开 SFW 视频）；原报告作品缺链接无法复测；未采集音频输出。`#169` 和 `#156` 均保持开放，已在 `#169` 回复 `v0.7.6` 发布信息邀请报告人复测。
- 本次 `docs:` 同步 PR 仅更新回归记录与 `.agent` 状态文件，不触发客户端发版。下一步等待 `#169` 报告人用 `v0.7.6` 复测反馈，Android 登录继续按 [T-016](TASKS.md) 跟进。

### 2026-12-23 Windows 视频播放候选验收（#169）

- 核对联合 CI [51229519994](https://github.com/redtidev1918/DAViewer/actions/runs/51229519994)（`915d88134a7a663a9c263220e28f1c0c5f004c99`）：4 个 job 全部通过（`quality`、`ubuntu-latest`、`windows-2022`、`macos-26`）。
- Windows 候选包 `DAViewer-0.7.5-win-video.169-915d881-x64.zip`（SHA-256 `da11f6cd9b10d87c0b3852bec5583a9b64b2caea9ebf4947384ceb47e7edb24e`）已完成后台无前台干扰实机验收（替代公开 SFW 视频 `https://www.deviantart.com/saberstudio/art/SendMeOnMyWay-Map-Part-2-1038862813`，原报告作品缺链接无法复测）。
- 实测结果：`buildRevision` 匹配 `915d88134a7a663a9c263220e28f1c0c5f004c99`，进程加载 `fvp.dll`、`mdk.dll`（MDK `0.41.0`，git `563feb8`）并动态加载 `ffmpeg-9.dll`；连续 6 帧截图确认为持续变化的白虎奔跑动画（相邻帧变化比例 `0.5071`–`0.9323`），控件显示播放状态且进度从 `0:02 / 0:08` 推进到 `0:04 / 0:08`（间隔 `2.06s`）。详情见 [REG-032](../docs/regressions/032-windows-video-playback.md)。
- 未测项与边界：原报告作品无法复测；后台静默验收未采集音频输出；本次运行期间网页会话显示未登录（不影响 OAuth API 和该公开视频播放）。未运行新的 Dart 测试或构建（本轮仅补验收证据与记录）。
- 已在 [#169](https://github.com/redtidev1918/DAViewer/issues/169) 回复测试结果；#169 和 #156 均保持开放，PR [#170](https://github.com/redtidev1918/DAViewer/pull/170) 暂不合并、不发版、不改正式发布资产。
- 工作树未提交改动：`docs/regressions/032-windows-video-playback.md`、`.agent/TASKS.md`、`.agent/HANDOFF.md`。下一步待负责人决定是否合并 PR #170 及安排版本发布。

### 2026-12-23 Windows 视频播放修复候选

- [T-021](TASKS.md) 对应 Windows 视频后端与初始化失败恢复。保留 DAKit 1.2.1 正式依赖。回归用例、产物和实测范围见 [REG-032](../docs/regressions/032-windows-video-playback.md)。
- 格式检查、分析、13 项定向测试、706 项全量测试和文档构建通过。原作品链接缺失，按用户确认选公开 DeviantArt 视频。候选与 Issue 保持开放，等待 CI 与实机验证。

### 2026-12-21 Windows 0.7.5 报告人复测记录

- 核对 #164、#165 的报告人回复和关闭状态。v0.7.5 的原环境复测、覆盖范围及原始回复见 [REG-031](../docs/regressions/031-windows-login.md#reporter-retest)。
- 文档构建、Dart 格式检查、静态分析和 705 项测试通过。未新增设备测试。Android 登录继续按 [T-016](TASKS.md) 跟进。

### 2026-12-19 DAViewer 0.7.5 发布与回访

- [T-020](TASKS.md) 完成。正式依赖、CI、标签、下载包和线上下载页见 [REG-031](../docs/regressions/031-windows-login.md#release-0-7-5)。保留 `v0.7.3` 标签。DAKit 旧版本 PR 的待发布标记已按组件标签和 pub.dev 实际结果更正。
- 只读复核了两条回访，未关闭 Issue。下一步分别看 T-018 的系统代理下表单和 T-019 的原窗口回传。Android 的 T-016 仍开放。本次发布未操作用户桌面，未在正式包上重新登录、安装 Android 或验证 Google 登录。
- 发布后仅更新工作记录和回归证据，无应用、版本、依赖或发布流程改动。

### 2026-12-19 正式依赖复验与 0.7.5 发布准备

- [DAKit #55](https://github.com/redtidev1918/DAKit/pull/55) 发布完成，已核对组件提交与 pub.dev 文件，见 [REG-031](../docs/regressions/031-windows-login.md#published-sdk)。本次客户端提交只涉及依赖、联合 CI 与记录。修复代码和双语发布说明见 `4c5f6c0`。
- Flutter 3.47.1 首次获取依赖时本机缺少 Windows 符号链接权限。在生成目录为 10 个插件建立并核对目录联接后，`flutter pub get` 成功。锁文件无 SDK 覆盖。格式、分析、定向 423 项、完整 705 项、联合 CI 信任条件测试和文档站构建通过。测试使用当时 manifest 版本 0.7.4。
- 实机结果只适用于此前的候选构建。本次未操作桌面、未安装 Android、未重复授权。后续按 [T-020](TASKS.md) 核对 [#166](https://github.com/redtidev1918/DAViewer/pull/166) 的 CI、版本 PR、发布资产与下载页。

### 2026-12-19 Windows 第七版推荐与会话恢复

- 沿用 `codex/windows-login-recovery` 的未提交登录修改。修正 Windows Cookie 顺序与过期时间、首页验证期间点「完成」提前退出的问题。第六版现场失败、第七版输入指纹和实测分见 [REG-031](../docs/regressions/031-windows-login.md#embedded-session-and-personalized-feed)。
- 客户端格式、分析、定向及完整测试通过。未在第七版重试 Google、首次授权、滚动翻页或重启后的画面检查，未安装 Android。继续发布前先核实 [DAKit #55](https://github.com/redtidev1918/DAKit/pull/55) 的正式包，再移除联测覆盖并复测。

### 2026-12-19 Windows 第六版网页会话与推荐验收

- 固定第六版 x64 和 DAKit 联测提交 `5bf4aab`。产物、首次启动、验证入口和推荐请求分开记录在 [REG-031](../docs/regressions/031-windows-login.md#embedded-session-and-personalized-feed)。不要把第五版的回调成功或旧缓存显示当作第六版推荐恢复。
- 此前该构建的格式、分析、339 项定向测试和 696 项完整测试通过。复核运行程序与 24 个打包文件，实测系统代理下从 403 进入登录表单。此轮未重新编译或重跑 Flutter 测试。未改代理、未清数据，未安装 Android、未合并、未发布。
- 工作树保留登录页、桥接、双语文案、推荐缓存竞态、测试及文档的未提交改动。客户端仍固定 SDK 的 Git 依赖。继续同一窗口的同账号验证，按[实机门禁](../docs/release-gate.md)分别核对快照、首屏和退出后重启。用户不再要求复试 Google，#156 仅添加了 `help wanted`。

### 2026-12-19 DAKit 与 DAViewer 联合登录候选

- 沿用 `codex/windows-login-recovery`。已将负责人要求写入 [D-0002](DECISIONS.md)、仓库入口、本机项目偏好和[联合开发与验收](../docs/architecture.md#联合开发与验收)。SDK 入口为 [DAKit #54](https://github.com/redtidev1918/DAKit/pull/54)，客户端为 [DAViewer #166](https://github.com/redtidev1918/DAViewer/pull/166)。应用锁文件和联合 CI 选择相同 SDK 提交。依赖覆盖仅限联测。
- **Code Verified**。SDK 工作区格式、分析、定向 28 项和完整 273 项通过。应用定向 238 项通过，分析发现两处缺少大括号，修正后格式检查 255 文件、分析及完整 692 项通过。联合 CI 信任条件测试和文档站构建通过。Windows 系统代理下已打开第五版，Android browser4 无连接设备。产物与实测边界见 [REG-031](../docs/regressions/031-windows-login.md#browser-first-candidate) 与 [REG-030](../docs/regressions/030-android-social-login-web-session-handoff.md)。
- 提交包含登录代码、测试、锁文件、联合工作流与文档。不含本机配置、凭据或二进制。SDK 预演初次因 Windows 缺少 unzip 失败，跟进 [Actions](https://github.com/redtidev1918/DAKit/actions/runs/50466216616)。未完成真实 Google 登录、原窗口有效回调、推荐和重启验收，未安装 Android，未合并或发布。下一步只核对当前候选的脱敏事件和同账号验证结果，正式发布前切回 pub.dev 并复验。

### 2026-12-19 Windows 退出与授权回传、Android 浏览器授权同步

- 在 `codex/windows-login-recovery` 原工作树继续。处理 Windows 原生权限空响应与退出崩溃，保留授权弹窗，补上 Windows 和 Android 的浏览器授权提示，以及 Windows 登出后环境创建失败的回归。见 [REG-031](../docs/regressions/031-windows-login.md) 和 [REG-030](../docs/regressions/030-android-social-login-web-session-handoff.md)。
- 本地 **Code Verified**。最终源码格式和 analyze 通过，完整测试 677 项通过。Windows 系统代理下显示登录表单，模拟授权双进程集成与隔离退出通过。真实用户的内嵌与 Chrome Google 验证均未完成 DeviantArt 授权。未验证真实回调、Cookie 落盘、个性化推荐或会话重启。ADB 未发现设备，Android 未安装。未修改代理设置，未提交转储或凭据。
- 提交范围包括现有登录改动、Windows runner 与构建补丁、测试、双语文档、回归记录、0.7.5 说明和此前保留的 0.7.4 记录。Windows 第四版和 Android browser3 位于下载目录下的 `DAViewer-Login-Test-20261219`。远程检查以 PR 为准，未发布。后续以能够完成 DeviantArt 授权的账号验收 T-019，保留 #156 开放。

### 2026-12-19 Windows 候选版登录日志复核

- 复核唯一匹配候选版本的运行日志、网页验证历史和同进程转储元数据。真实登录未进入授权回调，随后发生原生崩溃。时间线和证据边界见 [REG-031](../docs/regressions/031-windows-login.md#google-sign-in-attempt-on-the-candidate)。未读取凭据或 Cookie 值。转储仅保留在本机。
- 本轮只更新 REG-031、STATUS、TASKS 与交接记录，保留此前未提交的候选代码、测试、文档。未重启应用、重登、重建客户端、重跑 Flutter 测试或发布。下一步确认用户是否主动关闭窗口，再分开排查 Google 回跳与插件销毁。

### 2026-12-19 Windows 与 Android 本地候选包

- 用户已允许候选打包，明确不发正式版。两份产物和 SHA256SUMS.txt 位于本机下载目录的 `DAViewer-Login-Test-20261219`。Windows 使用先冻结的源码，Android 使用后来包含浏览器授权入口的工作树，两者不可互代验收。详见 [REG-031](../docs/regressions/031-windows-login.md#local-candidate-run) 和 [REG-030](../docs/regressions/030-android-social-login-web-session-handoff.md)。
- Windows 已解压并启动，当前用户的 dakit 处理程序已指向该候选。系统代理开启，登录页已渲染。第二进程使用合成回调验证投递和拒绝，未代用户登录。下一步在用户完成授权后只核对脱敏阶段、交换次数、同账号 Web Session、首条个性化请求与重启恢复。此轮未测真实授权、未改变代理设置。
- Android 已构建独立调试 APK，ADB 无设备，未安装。先试浏览器授权，选择 REG-030 接收回调，必要时在应用内点「验证网页会话」。网页 Cookie 不跨浏览器复制，403 是否还会出现需真机确认。
- 最终源码 **Code Verified**。251 个文件格式检查无差异，Flutter analyze 无问题，Android 相关定向 41 项及全量 672 项通过，文档构建和 git diff --check 通过。未运行远程 CI、未合并、未推送、未发布、未改动 Issue 或标签。分支 `codex/windows-login-recovery` 保留源码、runner、测试、中英文文档、回归记录和 .agent 未提交变更，含此前发布记录。

### 2026-12-19 Windows 登录修复候选

- `codex/windows-login-recovery` 基于 `67bffb5`。保留原有 0.7.4 发布记录和前次排查记录。登录、隐藏刷新、Cookie 操作共用 WebView2 环境。Windows 内嵌授权从顶层导航接收回调，系统回退由原窗口异步激活。复现、修复边界和验收清单见 [REG-031](../docs/regressions/031-windows-login.md)。
- 本地 **Code Verified**。Flutter 3.47.1，Dart 格式检查 250 文件无差异，`flutter analyze --no-pub` 无问题，版本参数 0.7.4，定向 82 项、完整 670 项通过。Windows 测试宿主仍打印既有的 Dart isolate 回调诊断，未导致用例失败。MSVC 对 main、win32_window、flutter_window 编译单元的 /W4 /WX 检查通过。原版 app_links DLL 双进程测试覆盖冷启动、成功后慢恢复、拒绝和超时，四项通过。文档站构建成功，仍有大分块提示。
- **Partial**。按用户要求未重打包，未安装、未用真实账户授权、未复测保留会话，未运行远程 CI 或发布。未修改 GitHub Issue、标签或正式版数据。应用源码、Windows runner、测试、中英文文档、回归记录及 .agent 记录均在本地未提交。完整安装包与受影响机器上的表现仍待确认，运行中切换手动代理也未做实机验证。
- 下一步按 T-018、T-019 分开验收。用户允许生成候选包后，先检查系统代理开启时登录表单能交互，再用真实事务检查原窗口完成授权、持久化与重启恢复。不得采集回调 URL、验证码、授权码、State、令牌或 Cookie 值。

### Windows 0.7.4

两份报告对应 Windows 11 x64、WebView2 159.0.4402.55、DAViewer 0.7.4+243（`829b9fc`）。本地 `67bffb5` 的 lib、windows、pubspec.lock 与发布提交一致。本轮仅核对报告和源码，未构建、安装、运行实机登录或执行测试。工作区原有 0.7.4 发布记录，本轮补充 TASKS 和 HANDOFF，均未提交。

- **T-018 · Partial**。[报告](https://github.com/redtidev1918/DAViewer/issues/164) 的开关对照把失败定位在控制器创建阶段。启动时 AppRuntime 准备 WebView2 环境，WebViewProxyManager 在系统代理开启时也加上代理参数。隐藏刷新和 Cookie 管理使用此环境，登录页的 InAppWebView 未传环境。Windows 插件 0.6.0 缺少环境 ID 时再次以默认选项创建环境。两条路径都用默认数据目录。共享浏览器进程选项不一致可触发 ERROR_INVALID_STATE，报告中的通用异常未携带 HRESULT。[Microsoft 文档](https://learn.microsoft.com/en-us/microsoft-edge/webview2/reference/win32/webview2-idl)
  - 下一步先用原包对比开关两组的 WebView2 进程参数、数据目录及环境与控制器创建的 HRESULT。通过条件是系统代理开启时原窗口实际呈现可交互的登录页。
- **T-019 · Partial**。[报告](https://github.com/redtidev1918/DAViewer/issues/165) 中外部协议确认后未完成授权。插件通过 Fetch.requestPaused 的 Document 请求触发导航策略。app_links 7.2.2 用窗口类与可执行文件路径匹配，用 5 秒 SendMessageTimeout 发送 WM_COPYDATA，成功后操作窗口，失败可继续启动第二实例。WebViewOAuthBridge 仅在代际和 State 匹配后记录接收。假 State 缺少接收日志无法定位丢失点。
  - 下一步在可打开页面的同一配置下，观察第二进程等待栈、原窗口 WM_COPYDATA 应答及 Dart 过滤前事件，记录阶段和布尔结果。假回调只验证传输及拒绝。真实当前事务须在原窗口完成一次交换，二次激活正常退出。勿采集 URI、授权码、State 或凭据。

### 2026-12-11 DAViewer 0.7.4 发布

- 更新说明修复已合并。版本 PR 的 macOS 发布预演首次取消，单项重跑通过后，版本 PR 全绿并合并。已发布源为 `829b9fcd6790192650719be7b0f31eb1386cdc5f`，沿用已发布的 DAKit API 1.2.0、Core 2.0.0、Flutter 1.1.0、Web 0.3.1。[修复 PR](https://github.com/redtidev1918/DAViewer/pull/162) · [版本 PR](https://github.com/redtidev1918/DAViewer/pull/163)
- **Release Verified**。GitHub 发布三平台安装包的 SHA-256 与 `SHA256SUMS`、`RELEASE-METADATA.json` 一致。中英文线上下载页均显示 v0.7.4 并指向三个正确资产。已核对 `v0.7.3` 标签对象未变，Issue #156 仍开放。未安装正式包或执行真机 Google 登录。[发布运行](https://github.com/redtidev1918/DAViewer/actions/runs/48690376070) · [0.7.4 发布](https://github.com/redtidev1918/DAViewer/releases/tag/v0.7.4)
- 当前工作区未提交内容为 STATUS、TASKS 和本交接的发布记录。应用修复和发布说明均已在 main。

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

