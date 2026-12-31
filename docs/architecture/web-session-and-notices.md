---
title: 网页会话与提醒架构
description: 网页会话统一验证链、Cookie 恢复规则与会话提醒的状态管理架构。
---

# 网页会话与提醒架构

## 问题

网页会话状态被多个页面各自判断：Home provider、登录页 WebView、Cookie 恢复、
服务端检查互相独立，此前曾出现重复请求、重复提醒和挑战次数耗尽。

当前实现统一调度验证，并由会话状态控制器发布结论。

## 原则

启动验证使用普通 HTTP 与真实浏览器两条路径。已经声明登录的会话，
普通 HTTP 返回匿名、挑战页、无法解析或超时，都需要交给真实浏览器复核；
不能因为 HTTP 路径无法确认，就跳过浏览器并阻止推荐页。
HTTP 探针最多等待 10 秒，浏览器探针最多 20 秒，推荐页单次请求总预算为 60 秒。
浏览器确认后重新读取其 Cookie 再保存，避免把导航前的旧 Cookie 写回持久化快照。
保存失败会记录错误，但不能把已确认的运行时会话降级为“无法确认”。

Cookie 恢复不能只检查 `userinfo`：它携带的账号名不代表认证 Cookie 完整。
同一账号恢复时补齐缺失且未到期的 Cookie，保留浏览器已经轮换的值；
跨账号不恢复。真实页面明确报告匿名，即使没有 CSRF 也需要重新登录；
页面缺少身份字段或加载挑战页仍属于“无法确认”，不能据此判断 Cookie 已失效。

启动失败后的空推荐页，会在会话从未确认转为健康时自动重试一次。
已有作品时健康状态更新不刷新列表。手动重试可以绕过自动检查的退避，
但仍复用正在进行的检查，登录失效和挑战锁定仍要求用户处理。

1. 会话状态只有一个来源：`WebSessionStatusProvider`。
2. 服务端确认有 TTL 缓存与指数退避，UI 重建不触发验证请求。
3. 业务提醒由 `AppNoticeController` 管理，会话提醒由统一会话状态派生。host 放在
   Navigator 内的页面 overlay 中，被 push 的页面也提供恢复入口。
4. 登录页只接受手动刷新，App 不自动刷新挑战页。
5. Release 更新文本由每版本中文 notes 保证，并由 CI 校验。
6. `WebSessionCoordinator` 调度检查，不写入验证结论。页面和仓库层只上报信号或读取状态。
7. 只有 `WebSessionStatusController.applyVerification` 能写入结论，任何触发路径
   都不能绕过代际保护。

## 结构

```text
core/auth/web_session_status.dart      状态机 + TTL + 退避
core/auth/web_session_coordinator.dart 触发点：响应信号、到期调度、前后台切换
core/auth/media_session_signal.dart    媒体桥：非共享 Dio 栈的 401/403 上报
core/notice/app_notices.dart           统一通知模型
core/notice/web_session_notice.dart    跨路由关闭记录；确认恢复后清空
shared/widgets/app_notice_host.dart    提醒 overlay；传入 child 时覆盖整个路由
app/app.dart                           AppLifecycleListener 驱动 pause/resume，并包裹 router
features/web_login/...                 只消费状态、手动刷新、挑战锁定
features/home/...                      只消费状态，不直接打服务端验证
```

## 触发拓扑

`WebSessionCoordinator` 在共享 `runtimeProvider.dio` 上安装一个拦截器，并持有
一个单次定时器。冷启动在没有成功记录，或该记录已满 24 小时时请求检查。冷启动与前台时间阈值不是验证结果的有效期。

| 触发 | 来源 | 语义 |
| --- | --- | --- |
| `web-http-401` / `web-http-403` | 任意 `deviantart.com` 网页请求 | 网页接口明确拒绝 |
| `web-login-redirect` | 请求最终落到 `/users/login` | 服务器把请求送回登录页 |
| `web-mature-loggedout` | 响应 JSON 中嵌套的 `blockReasons`/`block_reasons` 含 `mature_loggedout` | 成年内容因未登录被降级 |
| `content-restriction` | 作品访问解析判定受限 | 媒体层发现的限制 |
| `media-image-403` / `media-preview-403` / `media-fullscreen-403` | 图片错误回调（`CachedNetworkImage`、`Image.network`） | 图片栈的 401/403 |
| `media-video-403` | 视频播放器初始化失败 | 播放器错误文本含 401/403 |
| `media-transfer-403` | 后台下载失败 | 下载失败码含 401/403 |
| `lease-expired` | 健康有效期或临时退避结束 | 前台单次检查，可根据结果重新安排 |
| `app-resume` | 前台恢复 | 无成功记录或上次成功超过 6 小时时检查；后台积压的拒绝信号优先复查 |

被排除的流量：CDN／图片主机（403 属于内容限制，不是会话证据）、验证用的首页
探针（避免验证链观察自己的回声）、OAuth 端点（拒绝原因在 API token，不在 Cookie）。

`shouldVerify` 要求已声明登录且当前不是 `needsLogin`。符合条件的拒绝信号合并在途检查，按 30 秒间隔限流。普通检查使用 5 分钟健康缓存与退避；媒体信号不强制绕过健康缓存。调度器记录验证异常，不中断原业务请求。

不经过共享 Dio 的媒体栈由 `MediaSessionSignal` 桥接：图片错误回调、
视频播放器失败与后台下载失败里“看起来像 401/403”的错误（缓存管理器的
`HttpExceptionWithStatus`，或错误文本中含 401/403 的平台异常）被上报到同一条
验证链。只有可归因于 DeviantArt 站点的 401/403 才上报；CDN 拒绝和无法确定来源的错误不触发会话检查。付费限制本身不改变会话状态。桥同样遵守闸门：未声明登录、
`needsLogin`、`locked` 或退避期内一律静默；没有 `ProviderScope` 祖先的组件
（例如脱离 App 的错误组件）静默丢弃，不抛异常。

共享 Dio 的拦截器不观察内嵌登录 WebView 的请求。媒体错误通过独立入口传递；直接报告 HTTP 错误的桌面视频组件也使用该入口。

## 状态

`unknown → healthy | anonymous | stale | locked | unavailable`

- `healthy`：DeviantArt 首页服务端确认 Cookie 属于当前账号，推荐页可用；
- `anonymous`：服务端明确返回匿名/过期，需要 App 内网页会话并更新 Cookie；
- `stale`：存在本地 Cookie，但服务端不再识别；
- `locked`：WAF 挑战上限，停止自动请求；
- `unavailable`：验证请求被 WAF/网络拦截且处于退避期，不误判为匿名。
- `unverified`：本地已有确认过的 WebView 会话，但一次纯 HTTP 探针无法确认，
  不是登出信号。

服务端验证由 `WebSessionVerifier` 读取首页 `@@publicSession`（`isLoggedIn` + `user.username`），
返回 `signedIn / anonymous / unavailable` 三态：只有首页确认了登录用户名才进入
`healthy`；WAF 或非 200 响应进入 `unavailable` 并走退避，不会伪装成登录提醒。
纯 HTTP 探针返回匿名而本地声明已登录时，改用真实浏览器探针（`web_session_refresher`）
仲裁，避免把 WAF 的假阴性变成登出。本地存在 Cookie 只代表有机会验证，不代表
会话有效。

推荐请求要求有效期内的服务端登录确认。确认缺失或超过五分钟时，先通过共享验证链
复核；`needsLogin` 阻止请求并提供登录入口。`unknown`、`unverified` 与 `unavailable`
不再放行个性化请求，验证受阻时显示“无法确认网页会话”，避免通用内容冒充推荐。
有效期内的确认可复用，拉取每页和下拉刷新无需重复探针。推荐接口返回 200 不会更新
会话健康结论；协调器继续复核。在途推荐完成前若确认失效或账号改变，结果也会被拒绝。

网页账号身份和推荐可用性分开管理。`personalizedSessionStatusProvider` 保留推荐
响应的能力状态。`vespa_content_group: 2` 是历史诊断信号，已确认登录的会话也可能收到它。当前接受该批作品，但不写入个性化冷启动缓存；不单独触发登录提醒、会话复核或判定会话失效。

作品恰好与每日精选相似，不构成 Cookie 失效证据。未知、缺失或格式错误的游标不
归类为通用回退；group 2 的含义基于历史回归记录，仍需要真实响应持续核对。网页登录
确认也不能保证推荐算法一定个性化。

Cookie 指纹变化会绕过近期健康缓存，重新验证。推荐请求完成前检查登录代际与发送
时的 Cookie 快照；即使同一账号重新登录，旧请求也不能提交数据或降级新会话。

## 提醒与恢复

`AppNoticeController` 持有业务提醒并去重；会话提醒直接派生自
`WebSessionStatusProvider`。`AppNoticeHost` 用底部 overlay 展示，避免覆盖
AppBar 与内容。`webSessionNoticeDismissalProvider` 保存跨路由的关闭记录：关闭同一
会话提醒后，切换页面不会重复弹出；确认 `healthy` 后清空记录，后续失效可再次提醒。
这个 provider 在 host 卸载后仍监听会话变化，因此在登录页恢复、再进入详情页也能
识别新的故障；恢复和再次失效发生在两次 UI 绘制之间时也不会丢失提醒。

提醒必须出现在用户当前所在的页面。host 需要 ambient `Overlay` 与 router
祖先，所以不能挂在 Navigator 之上：`AppShell` 与作品详情页把 `AppNoticeHost`
放在各自页面的 `Stack` 里；其余被 push 的路由（作者页、作品集、设置、代理/诊断、
Watching、通知、历史、标签）在 `router.dart` 用 `NoticeOverlay` 包裹，由它补一个
底部 `Positioned` 的 host。三种入口渲染的是同一个 provider 派生的同一条提醒。

恢复路径是闭环的：

```text
触发 → 验证链得出结论 → needsLogin → AppNoticeHost 显示登录入口
  → /web-login 完成登录 → markHealthy → 会话监听器协调推荐恢复
```

同账号网页会话确认后，`web_login_screen.dart` 调用 `markHealthy` 和 `artworkSessionRecoveryProvider`。推荐由健康状态与身份监听器恢复，登录页不直接作废推荐 Provider。`healthy` 期间关闭过的提醒视为已过期：回到 `needsLogin` 会再次出现。

## Release notes

每个版本在 `.github/release-notes/<version>.md` 提供中文说明，CI 检查发布正文
包含中文字符与“本次更新”小节。
