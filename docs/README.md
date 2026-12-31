---
title: DAViewer 文档
description: DAViewer 帮助中心：安装、登录、网络代理、搜索收藏、下载与常见问题；以及面向开发者的架构与发布文档。
---

# DAViewer 文档

**语言 / Language:** 中文 · [English](en/README.md)

DAViewer 是面向 Android、macOS 和 Windows 的 DeviantArt 第三方客户端。项目介绍和截图见 [README](https://github.com/redtidev1918/DAViewer/blob/main/README.md)。

## 帮助中心

第一次打开 DAViewer，不必先设置代理或导入 Cookie。按你的设备装好应用，打开一幅作品，再决定要不要登录。

1. **装好应用。** 在[下载与安装](download.md)选 Android、Windows 或 macOS；[快速上手](help/getting-started.md)会带你找到首页和底部导航。
2. **先逛一圈。** 不登录也可以看「每日精选」。想找某幅作品、某位画师或一个标签时，打开[浏览与搜索](help/browse-and-search.md)。
3. **需要个人内容时再登录。** 「推荐」、关注、收藏和通知使用你的 DeviantArt 账号。正常登录只要走官网页面；只有应用请你验证时，才需要在[登录与账号](help/login-and-account.md)查下一步。
4. **整理和保存喜欢的作品。** [下载与保存](help/download-artwork.md)说明原图和当前画质的区别；[内容屏蔽](content-filtering.md)说明怎样在本机隐藏不想看的作品。

页面打不开或图片一直转圈，先看[网络与代理](help/network.md)。推荐空白、更新和其他问题可以从[常见问题](help/faq.md)查起。

## 开发者文档

要改代码或准备发版，可以从下表找对应的说明。

| 任务 | 文档 | English |
| --- | --- | --- |
| 理解 SDK 与应用边界、数据流和手势 | [架构说明](architecture.md) | [Architecture](en/architecture.md) |
| 会话恢复与认证的实现契约 | [认证与会话恢复](authentication.md) | [Authentication](en/authentication.md) |
| 排查私有网页接口变更 | [网页适配器契约](web_adapter.md) | [Web adapter](en/web_adapter.md) |
| 代理机制与平台覆盖 | [网络与代理](networking.md) | [Networking internals](en/networking.md) |
| 配置工具链、本地构建和发布 | [构建说明](build.md) | [Build notes](en/build.md) |
| 核对发布条件和实机证据 | [发布门禁](release-gate.md) | [Release gate](en/release-gate.md) |
| 明确各层测试与验证要求 | [测试规范](TESTING.md) | [Testing](en/TESTING.md) |
| 查找历史缺陷、测试和未验证项 | [回归目录](regressions/README.md) | 英文索引，条目为中文或英文 |
| 阅读架构审计与迁移记录 | [架构审计记录](en/architecture/cookie-lifecycle.md)（共 4 篇，英文） | 同左 |

贡献流程见 [CONTRIBUTING.md](https://github.com/redtidev1918/DAViewer/blob/main/CONTRIBUTING.md)，安全报告见 [SECURITY.md](https://github.com/redtidev1918/DAViewer/blob/main/SECURITY.md)，社区准则见 [CODE_OF_CONDUCT.md](https://github.com/redtidev1918/DAViewer/blob/main/CODE_OF_CONDUCT.md)。OAuth、官方 API 映射、领域模型和传输问题请查阅 [DAKit 文档](https://github.com/redtidev1918/DAKit/blob/main/docs/README.md)。

## 文档维护

帮助中心与主要开发文档在 `docs/` 和 `docs/en/` 中成对维护。修改一页时同步对应语言；架构审计与回归记录保留各自原有语言；用户操作内容以帮助中心为唯一权威，工程页只保留实现契约并互相链接。历史更新见 [CHANGELOG.md](https://github.com/redtidev1918/DAViewer/blob/main/CHANGELOG.md) 和 [RELEASE_NOTES.md](https://github.com/redtidev1918/DAViewer/blob/main/RELEASE_NOTES.md)。

下载页由 `.github/scripts/update_download_page.py` 生成。修改页面措辞时改生成脚本；中文预览片段在 `download-preview.md`。
