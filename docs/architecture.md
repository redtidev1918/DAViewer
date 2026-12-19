---
title: DAViewer 架构说明
description: DAKit SDK 与应用的责任边界、数据流与手势交互的总体架构说明。
---

# DAViewer 架构说明

语言 / Language：中文 · [English](en/architecture.md)

本文说明 DAKit 与 DAViewer 的职责，以及作品数据、相关内容、手势和会话的处理规则。

## SDK 与应用的分界

- **DAKit** 负责 OAuth、官方 DeviantArt API 传输与 DTO 映射、领域模型、凭据安全存储与后台传输；可选的 `dakit_web` 包承载通用私有网页协议解析。
- **DAViewer** 负责 WebView 会话采集/刷新/持久化、能力路由、原生导航与手势、UI 状态，以及宿主侧缓存。
- 网页响应一律先映射为 DAKit 领域模型，再进入业务代码。业务层不得维护第二套作品模型。

在给应用层加绕行方案之前，先确认是不是官方响应被映射错了。映射与传输契约的问题在 DAKit 修；数据源组合、稀疏数据补全、缓存与展示的问题在 DAViewer 修。

## 联合开发与验收

DAViewer 与 [DAKit](https://github.com/redtidev1918/DAKit) 由同一团队维护。每次优化先说明受影响的用户行为，并沿调用链核对 `pubspec.lock` 实际解析的 SDK 版本、源码和已有测试。上游最新代码与客户端正在运行的代码可能不同。

1. **确定归属。** 优先复用 SDK 和维护中的开源组件。评估它们是否支持目标平台、现有回调地址、代理、凭据隔离和取消行为。需要自行适配时记录缺口。纯界面和宿主问题可只改 DAViewer。
2. **在缺陷所在层复现。** 协议或存储缺陷先在 DAKit 写失败用例并修复，再在 DAViewer 验证用户操作。以登录为例，SDK 决定哪个授权事务可接收回调，应用负责将回调送回原窗口、显示恢复入口并核验同账号的网页会话。
3. **固定候选。** 联测可临时引用 DAKit 的完整提交号。交接时记录两仓提交、锁文件解析结果、候选产物、两端测试及尚缺的真机证据。SDK 单测通过后仍要实测应用行为。
4. **按依赖顺序发布。** 先按 [DAKit 发布流程](https://github.com/redtidev1918/DAKit/blob/main/docs/RELEASING.md) 确认对应版本在 pub.dev 可用。移除临时覆盖，更新最低版本和锁文件，再跑应用门禁与受影响平台的验收。正式包不得依赖本地路径或联测用 Git 引用。

## 作品数据流

```text
官方 / 网页列表数据源
        ↓（可能是稀疏的 Artwork）
ArtworkStore.putAll
        ↓
信息流卡片 → 详情路由 → artworkDetailProvider
                            ↓ 缺少仅详情页才有的字段
                  deviation/metadata 适配器
                            ↓
                    ArtworkStore.setTags
```

列表接口合法地省略 tags 之类的字段，而 `deviation/{id}` 并不总能补回来。因此在专用端点 `deviation/metadata` 确认之前，空列表**不能**证明作品没有标签。`ArtworkStore` 单独记录这次解析结果（包括「确认无标签」这一结论），并在后续信息流刷新带回稀疏对象时保留已补全的标签。

规则：

1. 不要让每个信息流都急切拉取全部详情；只补当前可见界面真正需要的字段。
2. 没有合并规则时，不要用稀疏的列表对象替换缓存中的完整对象。
3. 把「确认无标签」的结果也缓存，避免真正无标签的作品每次访问都重新请求。
4. 补全失败可以隐藏该可选区块，但不得让作品详情页整体不可用。

## 能力路由与下载计划

数据源组合由 `SourceCoordinator` + `CapabilityPolicy` 表达，而不是散落在 provider 里。每个能力声明主源和可选备用源；结果必须区分 `success`、`empty`、`failed`、`unsupported` 和 `unknown`。确认的空结果是终态，不会自动触发回退；失败、不支持或未知才允许尝试下一个源。

作品补全用 `HydrationStatus.unknown / resolved / confirmedEmpty`，`mergeArtwork` 是稀疏列表、详情补全和刷新的唯一切入点。下载入口先走 `DownloadPlan`：它根据原图探测结果和当前展示媒体决定可下载资产；图片才允许降级到最高质量展示图，视频海报不得伪装成可下载。

### 预览卡片呈现

所有作品信息流共用 `ArtworkCard` 与预览宽高比辅助函数。卡片是纵向结构：图片保持自身宽高比（手机宽度视口下超宽媒体上限 1.6:1，桌面 2:1，用 `BoxFit.cover` 裁掉外侧边缘，保证缩略图尺寸下主体仍可辨认），标题与作者作为普通卡片区块渲染在图片**下方**，绝不叠在作品之上。新的信息流界面必须复用该卡片，不得恢复固定高度的覆盖层。GIF / 多图角标仍定位在图片本身上。

## 相关内容状态

网站推荐数据有两种受支持的服务端渲染形态：当前的流式 `window.__RCACHE__.relatedContent` 负载，以及旧的归一化 `window.__INITIAL_STATE__` metadata/entities。流式缓存完整时优先使用，否则解析回退到旧状态。缺少 `currentBiMetadata` 条目或缺少归一化实体属于**无法判定**，不等于「确认没有相关推荐」。只有当网站解析与官方回退都无错误地结束，才展示空结果。

相关**作品**在可用时取自网页数据源（它可能与旧预览不同），并回退到官方 `browse/morelikethis` 预览。精选/推荐**合集**只存在于官方预览中，因此 `moreLikeThisProvider` 总是请求官方结果并与网页作品合并（`mergeMoreLikeThisResult`）；这样合集栏目能稳定展示，而不会因为网页数据源偶尔返回作品就整体消失。

刷新相关内容是一次可等待的操作。期间已有卡片保持可见，结束时必须报告三种结果之一：已变化、未变化、仍为空。数据源失败要保留其网络、会话、服务或页面格式分类，不能被空回退掩盖。

Provider/解析器名称与原始异常信息属于诊断数据。用户可见文案只描述结果与下一步（检查中、已更新、未变化、无结果、请登录、检查网络、稍后再试）。

## 合集内容与作者发现

**合集完整内容**（`WebCollectionContentsFetcher`）：官方 API 只接受 UUID 形式的 `folderid`，而预览暴露的是数字 id，因此不存在官方完整内容通道。当有网页会话（Cookie + CSRF）时，DAViewer 读取网站自身的 `_puppy/dashared/gallection/contents` JSON 接口；否则回退到服务端渲染页面（`deviantart.com/{username}/favourites/{folderId}?page=N`，公开、无需会话）。两者作品结构相同，因此映射复用 `WebDeviationMapper.mapDeviation`。界面先立即展示预览里的作品，就绪后替换为完整列表，并提供「在网页中打开」作为兜底。

**合集封面**：「More Like This」预览只有时携带合集缩略图。未携带时，合集卡片通过 `gallection/contents` 惰性解析封面（`collectionCoverProvider`），避免卡片长期空白；文件夹图标占位只是最后手段。

合集卡片可以原生打开合集，目前不提供关注操作。官方 `user/watch` 用于关注用户；若新增合集关注，私有协议解析由 `dakit_web` 负责，会话与交互由应用负责。

**更多来自这位作者**（`MoreFromArtistSection`）：读取作者在官方 `gallery/{username}` 首页的其他近期作品。该区块用于从当前作品继续浏览作者的近期作品。

**相似作者**（`SimilarArtistsSection`）：`similarArtistsFrom` 从「More Like This」作品中提取作者。列表表示相关作品的作者，不等同于网站的专用相似用户推荐。未来新增私有协议解析时放在 `dakit_web`，会话采集和展示仍由应用负责。

## 手势归属

作品浏览与图片平移共享水平位移，因此归属取决于状态：

- 1x 缩放时，外层查看器可以识别水平作品切换手势。
- 缩放大于 1x 时，外层所有水平回调必须为 `null`；哪怕只注册一个 cancel 回调，也会引入竞争的识别器并可能抢走移动端的平移。
- 多图翻页优先消费位移。只有在内部首页/末页继续向边缘滑动时，才开始作品切换。
- 手势测试必须同时断言「预期位移发生」与「未触发意外的作品切换回调」。

## 认证边界

应用用 OAuth 账号统一用户身份，驱动每日精选、收藏、关注、画廊、下载等官方 API 功能。首页推荐另需已验证的网页会话。未登录是引导状态，不是信息流错误。每次可见的尝试都独占一个 OAuth/PKCE 事务，并在应用内嵌 WebView 中打开官方登录页（使用桌面 User-Agent）。账号选择、密码、注册、社交登录与安全校验都由 DeviantArt 的页面负责。`dakit://oauth/callback` 在 WebView 内被拦截并完成同一事务。同一 WebView 会话同时提供仅网页适配器所需的 Cookie 与 CSRF token，因此不需要第二次登录。

网页会话（Cookie 与 CSRF）与 OAuth 分别验证。推荐流依赖已登录的网页会话；确认匿名时提示恢复，不展示匿名 Cookie 返回的通用推荐，也不自动切换到每日精选。公开详情适配器失败时按能力规则重试、回退或隐藏可选区块。网页会话故障不清除有效 OAuth。完整规则见 [认证与会话恢复](authentication.md)。

会话恢复只读取当前的安全项（`DAViewer Account`）。0.2.139 之前预览版产生的临时 Keychain 项永不查询、也不自动迁移，因此无法访问的历史记录不会索要 Mac 密码或阻塞授权。临时的网络、上游、解析或安全存储失败都保留既有可用路由；只有凭据缺失/被吊销或用户显式登出，才进入未登录状态。隐藏的浏览器刷新可能轮换匿名 CSRF。页面不完整永远不等于已登出；与 OAuth 账号不一致的历史 Cookie 用户名会被清除。

设置、代理、诊断、更新与关于属于公开的恢复路径，必须在登录页也可达。

## 发布契约

- release-please 管理版本，核对 `pubspec.yaml` 与 `.release-please-manifest.json`。发布脚本通过 Dart define `DAVIEWER_VERSION` 传入应用内版本；安装包版本单独由 Flutter 设置。
- 当前 manifest 版本必须有 `.github/release-notes/<版本>.md` 中文正文，包含「本次更新」；CI 检查该文件。
- CI 执行 analyze、格式检查、测试，并构建 Android、macOS 与 Windows。
- Android 发版需要上传密钥库。macOS 当前构建脚本直接打包 Flutter release 产物，没有稳定预览证书导入或公证步骤，保留 `macos-unsigned-preview` 标记。工具链和发布参数见 [构建与发布](build.md)。
- 发布保留策略配置为一个 stable、一个 prerelease 和两个失败草稿。

## 应用本地状态

作品访问原因、媒体解析和网页会话采用独立状态，来源与代际规则见 [作品访问状态与媒体解析](architecture/artwork-access.md)。

部分状态刻意只保留在客户端，永不同步到 DeviantArt：

- **通知已读状态**（`NotificationReadStore`）：DeviantArt 没有公开的「标记已读」接口，因此未读圆点是叠加在服务端 `isNew` 标记之上的本地状态。它只本地持久化，不假装同步。
- **用户偏好**（`core/settings/AppPreferences`）：语言、主题模式、可选手动代理、OAuth 会话证据与更新提醒状态（上次检查时间、已忽略版本）存放在 application-support 目录下的一个小 JSON 文件中。它们在首帧之前完成恢复，避免应用闪现默认值。
- **搜索兴趣**（`core/search/InterestStore`）：轻量的持久化标签浏览计数，用于跨重启驱动搜索页的个性化「推荐标签」。
- **访问历史**（`core/history/VisitHistoryStore`）：作品详情访问记录按最新时间去重保存，最多 200 条；入口在搜索页右上角，仅保存在本机。
- **网页会话 Cookie 快照**（`core/auth/WebSessionStore`）：已登录的 deviantart.com Cookie 与 CSRF/用户名状态一起快照，并在冷启动时平台 WebView 存储丢失（例如跨界应用更新）后重新注入。这能在不重新登录的前提下维持个性化 `rfy` 信息流；快照被限定在当前 OAuth 账号，不构成第二个身份。
- **主题模式**（`core/theme/ThemeModeController`）：跟随系统 / 浅色 / 深色，注入 MaterialApp 并与上述偏好一起持久化。

这些叠加层必须保持本地：新增服务器同步时，先确认官方 API 是否支持；协议与映射由 DAKit 负责，应用负责同步策略和展示。
