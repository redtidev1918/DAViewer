---
title: 认证与会话恢复
description: DAViewer 认证与会话恢复的实现契约：会话角色、冷启动、恢复事务与 Cookie 导入规则（日常操作见帮助中心）。
---

# 认证与会话恢复

语言 / Language：中文 · [English](en/authentication.md)

DAViewer 使用 DeviantArt 官方 OAuth 会话确认用户身份。应用内 WebView 展示 DeviantArt 和所选服务商的官方页面，由网站处理凭据和安全校验。DAViewer 不接收或保存密码。

## 用户指引

登录步骤、验证码、掉登录后的处理、Cookie 备份与导入、成人内容设置和应用更新的日常操作，见帮助中心的[登录与账号](help/login-and-account.md)与[常见问题](help/faq.md)；网络与代理的设置步骤见[网络与代理](help/network.md)。代理实现的覆盖范围见 [网络与代理](networking.md)。

本页其余部分描述会话实现与恢复规则，面向维护者。

## Android 恢复事务

v0.5.13 的 Android 回归记录没有确认 `rfy-4` 被作废的具体原因。这是该次故障的证据边界，不代表当前版本的实机结论。

恢复由 `WebSessionStatusController` 单点协调：冷启动、响应信号、前台恢复与 Feed 刷新共享 single-flight，账号代际变化使旧结果失效；不以 Cookie、OAuth 或 CSRF 单独授予健康状态。WebView 会话观察遵循保守判证：只有页面明确 `anonymous` 才是登出证据，首个样本不定论，复核后仍为匿名才完成登出；`confirmed` 立即完成，真实登出不受延迟影响。推荐请求由 `ArtworkFeedController` 持有所有权，未经判决链确认的凭据轮换按 `credentials_changed` 保守废弃。完整的事务规则、观察器判证与守卫细节见 [REG-021](regressions/021-android-session-recovery.md)。2026 年 10 月的任务材料见 [GitHub 历史快照](https://github.com/redtidev1918/DAViewer/tree/3bc2c95c1edf7def43a9dc9a7083955141c106de/docs/agent-tasks/session-recovery)。Android 第三方登录白屏和 OAuth/Web Session 衔接的证据与验收门禁见 [REG-030](regressions/030-android-social-login-web-session-handoff.md)。

诊断页的导出按钮合并最近 20 次启动日志，每次最多 512 KiB，标明截断并脱敏；界面上的最后 120 行仍只是一段预览。每次启动独立文件不覆盖旧日志。日志及时串行刷盘，但不能保证突然断电/强杀瞬间的最后一条写入。日志带 buildRevision；候选 APK 的签名和该 SHA 必须核验后才用于覆盖升级。

状态对应：unknown=尚未恢复，healthy=verified，unverified/unavailable=inconclusive，anonymous=明确匿名，locked=blocked。恢复中与人工交互属于事务阶段，保留已有 UI 状态契约。

## 单入口登录契约

未登录时，打开登录页即启动 DAKit 的 OAuth/PKCE 事务和 5 分钟回调计时。应用在内嵌 WebView 中打开 DeviantArt 授权地址。收到有效的授权成功回调后，原 WebView 只加载一次首页，重新开始有时限的网页会话观察。

原生与内嵌回调必须匹配当前事务的 `state`，同一事务只接收一次。内嵌回调还须来自该事务所属的 WebView。
冷启动原生回调必须匹配安全存储中的待完成事务。DAKit 负责 PKCE 校验和换票。
Android 在 Manifest 关闭 `flutter_deeplinking_enabled`，避免 Flutter 路由与 `app_links` 重复处理回调并提前移除登录页。

Windows 在共享 WebView2 环境注册 `dakit`，通过顶层 `NavigationStarting` 对应的
`onLoadStart` 接收回调。302 跳转可能跳过插件的 Fetch 拦截。回调没有网页响应，
不会将授权码写进导航历史。若 Windows 通过系统协议激活应用，`app_links` 将 `dakit://oauth/callback` 交回原窗口。
收到窗口应答后，由原窗口异步恢复前台。日志中 `native redirect observed` 表示
原生事件到达 Dart，`callback received` 表示当前授权事务已接收回调。

Windows 登录页为官方页面上由用户操作触发的授权弹窗绑定原生窗口 ID，保留发起页。
登录、弹窗与后台验证都显式拒绝网页设备权限，避免插件读取空响应。当前 ZIP 版使用
WebView2 的默认数据目录。换目录运行时，内嵌浏览器不会自动继承旧目录或日常浏览器
的登录状态。Google 身份验证、DeviantArt 授权与网页会话分别验收，见 [REG-031](regressions/031-windows-login.md)。

授权超时后刷新会启动新的 PKCE 事务，不重载旧请求。OAuth 已有效但网页会话尚未确认时，「验证网页会话」在原 WebView 中打开登录页，供用户补验同一账号，保留已有授权。

账号加载完成会重新读取当前文档。自动关闭登录页需要同账号的 Web 身份、CSRF 和
已保存的 Cookie 快照。同步状态显示在 WebView 上方，观察到期后提示推荐会话尚未确认。
账号和 Cookie 保留；刷新可启动新的有界观察窗口。
旧窗口的迟到采样不能关闭页面或触发推荐请求。

Token、PKCE 和网页协议解析由 DAKit 负责。TokenStore 写入、世代复核和过期清理
处于同一个串行事务；调用者超时不释放尚未完成的原生 I/O 队列。同一世代的有效
迟到写入被保留，超时本身不是登出。应用同步启动 SDK 登出隔离，不等待宿主 I/O，
也不在旧清理失败后再次登出新账号。RFY 使用 SDK 公共 fetcher 的 `CancelToken`
和 `retryInvalidCsrf: false`，替代应用独立的 Dio/DTO 解析绕行。

登录、注册、找回密码和可选服务商由 DeviantArt 官方页面提供。用 Google 注册的账号应继续选择 Google，仍可能遇到 403。
应用不模拟服务商按钮点击、不复制系统浏览器的 Cookie。账号选择和人机验证由用户在页面中完成。

## 会话角色

- **OAuth 会话**（安全存储）驱动官方 API：每日作品、作品查询、收藏、关注与下载，以及搜索结果中的用户列表。
- **网页会话**（WebView 的 Cookie 加 CSRF token 与登录态，本地持久化并在启动时恢复）驱动仅网页可用的适配器：个性化 `rfy/deviations` 信息流、合集内容，以及搜索结果中的作品列表（优先网页端点 `_puppy/dabrowse/search/deviations`，官方 `browse/home?q=` 作为回退）。已登录 Cookie 会快照进应用自身存储，并在冷启动时平台 WebView 存储丢失（例如跨界应用更新）后重新注入。恢复后仍需确认网页会话有效。

网页会话的 Cookie、CSRF 和账号信息使用平台安全存储，独立于 OAuth token。升级时自动迁移应用支持目录内旧的 `web_session.json`：写入安全存储并读回验证后才删除旧文件。存储不可用或数据损坏时保留原凭据供重试，不回退到明文写入。迁移成功前，旧文件仍等同于登录凭据，请勿复制或公开。

网页身份可以先于 OAuth 账号到达；账号加载后会重新采样当前文档，避免等待不会再发生的导航。CSRF 和 Cookie 本身不是健康证据，旧账号世代的观察不能覆盖新状态。

持久化的 Cookie 快照保留每个 Cookie 的完整元数据（域名、路径、过期时间、
Secure/HttpOnly），而不是折叠成 `name→value` 表：同名的 `.deviantart.com` 与
`.www.deviantart.com` Cookie 不会互相覆盖，恢复时按原元数据写回 WebView，从而
避免应用更新后平台 Cookie 存储丢失导致被迫重新登录。旧的 `name→value` 快照在
读取时自动迁移。服务端验证（`check`）合并并发调用、共享同一次在途校验，并用
代际计数丢弃迟到的匿名/失败结果，防止旧校验覆盖更新一次的登录成功状态。

**只有 OAuth 已登录（或刚完成）时，服务端确认的网页会话才会让登录界面关闭。**
首次登录时网页 Cookie 先确认也绝不提前关闭，登录页会等 OAuth 完成；仅重建
网页会话（OAuth 已登录）时仍会自动关闭，不会再次索要授权。

等待期间用户可以取消并重新打开。取消或开启新尝试都会清除待处理事务，避免过期回调吞掉后续登录。设置、代理、诊断、更新、关于、语言与外观在登录前均可达。

只要应用进程存活，内存中的 PKCE 事务就是权威。它的安全存储副本只用于进程重启后恢复回调：写入、读取或清除该恢复副本失败，绝不能推翻仍在进行的授权结果。只有新 token 已安全存储，登录才被判定成功。

## 冷启动契约

1. 没有冷启动 OAuth 回调时，跳过待处理事务存储，只读取当前 OAuth token。
2. 只有凭据缺失或被吊销才判定为未登录。临时性的网络、上游、超时、解析与 Keychain 不可用故障都保留既有会话。
3. 只有在安全存储成功读写 token 之后，才记录非敏感的会话证据。这能避免首次运行的网络错误把匿名用户送进首页，同时保住老用户的离线恢复能力。
4. 显式登出会清除当前 OAuth 存储、会话证据与 WebView Cookie。

`oauthSessionKnown=false` 是显式登出的权威证据：即使清理 token 时安全存储失败，
下次冷启动也不会因为遗留 token 重新进入 `signedIn`。
网页 Cookie 的可用性也由 DeviantArt 首页服务端验证
（`@@publicSession.isLoggedIn` + `@@publicSession.user.username`），本地存在 Cookie 不等于会话有效。裸 HTTP
首页探测可能被 WAF 干扰，但 `rfy/deviations` 成功**同样不是**健康证据：匿名
Cookie 也能拿到 HTTP 200 的通用内容。匿名探测结果由真实 headless WebView
(与登录相同的 Cookie 栈）仲裁：确认同一账号 → healthy；真实浏览器**经复核确认**
匿名 → anonymous 并提示重新登录；真实浏览器无法作答（挑战/网络）→ 保持
unverified，绝不静默降级。本地空 Cookie 与瞬时读取失败在已登录账号下同样只产生
unavailable，不产生匿名结论。

headless 探测使用共享观察器的有界窗口，不再靠三次加载停止计数结束。
挑战页、缺失身份和初始化中的页面均不产生匿名结论；导航完成后继续采样。
首个 anonymous 样本触发一次 reload 佐证，复核仍匿名才返回 anonymous；
截止时仍无可信身份则返回 unavailable（→ unverified），**绝不返回 anonymous**。

个性化推荐的首屏请求有明确所有权（见
[REG-019](regressions/019-first-page-request-ownership.md)）：验证恢复与显式重试
属于同一事务，只发一次请求；`refresh()` 在当前页仍属于同一会话上下文
（CSRF + Cookie 指纹）时是幂等的，上下文轮换（Cookie/CSRF 变化）则必须重新取；
用户手势（下拉刷新、重载）走 `forceRefresh()`，总是重新请求。登录确认**不再**
`invalidate` 推荐 Provider——恢复由健康转变监听与会话身份 select 接管。
推荐缓存只是冷启动预览（见
[REG-020](regressions/020-personalized-feed-cache.md)）：按账号隔离、带版本与原子写，
缓存不可用或失败都不得阻塞或破坏实时推荐请求。

职责边界（见 [REG-011](regressions/011-session-boundary-refactor.md)）：只有验证层能产生 verdict；Cookie 存储、
后台探测（只轮转 CSRF）、feed 成功/失败、UI 都没有写权限。所有 verdict
变更经由 `WebSessionStatusController.applyVerification` 单一入口，带代际
保护与 source 日志；`webSessionReadyProvider` 只表示启动 readiness，不等于
会话健康。

## 使用中发现 Cookie 失效

会话失效的触发点只有一个：`WebSessionCoordinator`。它在共享 HTTP 客户端上观察网页响应——HTTP 401/403、最终落到 `/users/login` 的重定向、响应中嵌套的 `mature_loggedout`——。协调器在健康确认有效期或临时退避到期时安排一次检查。没有成功记录或上次成功超过 6 小时时，返回前台会触发检查；后台期间积压的拒绝信号优先复查。CDN／图片主机、验证用的首页探针与 OAuth 端点不作为会话证据。触发层只上报信号，不产生结论：明确的网页登录限制或原因不明的模糊预览可提交复核信号；是否绕过五分钟健康缓存由触发来源决定，明确的纯付费限制不单独触发 Cookie 校验。同一批卡片共享在途校验，后续触发间隔至少 30 秒，并遵守网络和验证页面的退避状态。模糊图本身不能证明 Cookie 失效；仍由上述服务端验证链判断。拓扑与排除规则见 [网页会话与提醒](architecture/web-session-and-notices.md)。

确认匿名后，主页面和作品详情页均显示重新登录入口。网络错误或验证页面不会被报成 Cookie 过期。登录页确认会话恢复后，会清除作品媒体的旧解析标记，并重新加载详情、附加图片、原图查询和更多推荐。

更多推荐中的可疑预览还会通过官方 OAuth 详情接口核对同一作品。官方查询失败时，可回退到完整网页详情。作者与作品路径匹配、返回明确媒体或访问限制后，才更新缓存；真实付费限制继续保留。两种来源都无法确认时保留服务端预览，不修改模糊图 URL。详细状态规则见 [作品访问状态](architecture/artwork-access.md)，回归记录见 [REG-013](regressions/013-mature-related-preview.md)。

## 认证事务生命周期

所有登录入口（首页、设置、每日精选、关注动态、收藏、通知）最终都进入同一个
`AuthController` 登录事务：

1. 发起新授权时，`AuthController.retryLogin` 先取消遗留的 OAuth 事务，再新建 PKCE 事务。
2. OAuth 回调/token 写入成功后，账号资料加载完成才把全局状态收敛为 `signedIn`。
3. 网页 Cookie 由 `WebSessionVerifier` 读取 DeviantArt 首页进行服务端验证；
   只有 OAuth 与 Web Session 都满足契约，登录页才自动关闭。
4. 每次登出、取消或新建登录都会递增认证代际；旧的在途账号加载/回调不能把状态
   改回 `signedIn`。
5. 依赖 OAuth 的 Provider（每日精选、关注动态、收藏、通知）统一 watch
   `AuthController` 的账号身份；身份变为 `signedIn` 后自动 invalidate 并重新拉取，
   不依赖任何页面手动刷新或空状态残留。

状态语义：

- `signedOut`：OAuth 不存在/被明确吊销，或者用户显式登出；
- `signedIn`：OAuth token 与账号资料已收敛，服务端 API 可用；
- `anonymous`：网页 Cookie 被 DeviantArt 明确判定为匿名/过期，只影响网页推荐，
  不把有效 OAuth 误杀；
- `unavailable`：WAF 拦截、HTTP 非预期响应或网络错误，走退避，
  不等同于未登录，不触发重复登录提示；
- `signingIn / signingOut`：登录/登出进行中。

token 与恢复存储使用 `DAViewer Account` Keychain 服务；更早的 ad-hoc 项不查询，避免历史记录阻塞授权。当前 macOS 构建脚本没有导入稳定预览证书或公证步骤，因此更新后仍可能出现系统钥匙串授权提示。

本地 `ad-hoc / 无 TeamIdentifier` 是接受的环境限制，不因缺少付费 Developer ID 签名阻止发布；应用自身重复读写、删除或创建 Keychain 项仍需排查。发布验收见 [发布门禁](release-gate.md)。

首页 **推荐 / For you** 标签是网站的个性化 `rfy/deviations` 信息流，使用 WebView 的 Cookie 与 CSRF token 拉取。它需要已登录的网页会话；网页会话缺失、正在恢复或被权威判定匿名时，该标签展示登录/恢复提示，**绝不静默渲染匿名 Cookie 拿到的通用内容**，也绝不自动切到 **每日精选 / Daily** 标签（该标签使用官方 OAuth API，不依赖网页会话，只在用户主动切换时显示）。产品上不得把这两个数据源表述为等价。

推荐页先取得五分钟内的服务端登录确认。确认匿名时提示登录；网络或挑战页面导致
无法确认时停止加载，并提供网页登录入口，不会直接宣布 Cookie 过期。

网页登录有效也不代表推荐内容一定经过个性化确认。历史上记录过 `vespa_content_group=2`
游标与通用回退内容的关联（REG-009/022），但该信号**未经协议确认**：服务端确认
已登录的会话同样会收到它。因此疑似通用批次会照常显示，绝不写入个性化冷启动
缓存，也**不单独**构成登录问题或用户可见的降级告警（REG-024 RC1，仅记录诊断
日志）；真正的会话失效仍由权威判决链识别并展示恢复入口。

## 公开网页适配器

少数详情页功能需要未公开的公开网页数据，例如数字 id 解析与合集内容。内嵌 WebView 的网页会话（Cookie 与 CSRF token）按需提供这些能力。这些公开详情适配器不要求单独登录；不可用时按能力规则重试、使用预览或官方 API 回退。首页个性化推荐的会话要求见上文。

历史浏览器 Cookie 仅为兼容公开适配器而接受。若它们暴露的用户名与 OAuth 账号不同，会被清除，以防混账号数据。

## Cookie 导入契约

设置 → **账号 Cookie** 的查看、复制与导入操作步骤见帮助中心[登录与账号](help/login-and-account.md)。本节只描述实现契约：对话框优先使用 WebView 的实时 Cookie，WebView 存储不可读时回退到已持久化的快照；Cookie 等同于登录凭据，导出是用户主动的手动复制，诊断导出使用脱敏规则，不应附带 Cookie 或 Cookie 导出内容。

导入接受导出的 JSON、浏览器扩展 Cookie 数组（非 DeviantArt 域名会被忽略）或 `name=value; …` 形式的 Cookie 头，是应用中最敏感的写入操作，遵循严格的一账号规则（`evaluateCookieImportIdentity`）：

1. 导入的 Cookie 必须带有已登录的 `userinfo` 用户名；匿名粘贴会被拒绝。
2. 若已登录 OAuth 账号，导入的用户名必须与之一致。
3. 若 WebView 已有已登录网页会话，导入的用户名必须与之一致。
4. 冲突会在**写入任何 Cookie 之前**被拒绝。应用不把一个账号的会话叠加到另一个账号上。要切换账号需先登出。
5. 注入完成后会从 Cookie 存储回读用户名。若 DeviantArt 不认可所声称的会话（Cookie 过期/无效），则恢复原有 Cookie，不持久化任何内容。

导入校验通过后，应用持久化快照、更新网页会话状态并刷新 CSRF。仅导入网页会话即可使用网页适配器与个性化信息流。官方 API 仍需 OAuth/PKCE 授权。
用户可以关闭导入后的授权提示。之后在应用内授权时，WebView 可复用已验证的 Cookie。

`mature_content: true` 只是请求标记，DeviantArt 的账号浏览偏好仍具权威性；设置直接链接到官网浏览偏好，应用不绕过账号限制（用户侧说明见帮助中心[常见问题](help/faq.md)）。

## 面向用户的错误策略

原始端点名、解析器错误、HTTP 负载、包标识与服务商内部信息属于「诊断」。用户界面只说明失败原因与下一步可用操作。认证错误提供重试、重新打开、取消、代理与设置路径，但不会把服务商的挑战页面说成「应用网络故障」。安全存储错误绝不显示为原始的 “Unable to access”；token 存储失败与恢复记录清理告警会被区分开，避免把已完成的授权误报为网络或账号故障。
