---
title: 构建与发布
description: DAViewer 工具链准备、Android/macOS/Windows 本地构建与版本发布流程。
---

# 构建与发布

语言 / Language：中文 · [English](en/build.md)

本地构建使用与 CI 相同的工具链。版本和发布规则分别见 `pubspec.yaml`、`.release-please-manifest.json`、`.release-policy.yml` 与 `.github/workflows/release.yml`。

## 开发环境

安装 Flutter 3.47.1，并准备目标平台的构建工具。Android 使用 Android SDK；macOS 构建在 macOS 上进行；Windows 构建在 Windows 上进行。

```shell
flutter doctor
flutter pub get
flutter devices
flutter run -d <设备ID>
```

桌面设备 ID 为 `macos` 或 `windows`；Android 使用 `flutter devices` 列出的设备 ID。应用默认带有公开 OAuth client ID。使用自己的应用时，附加 `--dart-define=DAKIT_CLIENT_ID=你的_PUBLIC_CLIENT_ID`，并注册回调 `dakit://oauth/callback`。

## 固定工具链

| 组件 | 仓库固定版本 | 配置位置 |
| --- | --- | --- |
| Flutter | `3.47.1` | `.github/workflows/ci.yml`、`.release-policy.yml` |
| Android Gradle Plugin | `8.13.2` | `android/settings.gradle.kts` |
| Gradle | `8.14.2` | `android/gradle/wrapper/gradle-wrapper.properties` |
| Kotlin | `2.2.20` | `android/settings.gradle.kts` |
| flutter_inappwebview | `6.1.5`（精确版本） | `pubspec.yaml` |

升级 Flutter 或 WebView 插件时，同时验证 Android 与 macOS 子包的编译兼容性。

## 验证与构建

Dart 改动提交前的本地质量门（格式检查、`flutter analyze`、带版本 define 的测试）以 [测试规范](TESTING.md) 的 L1 命令为准，此处不再复述。

在对应平台执行 release 构建：

```shell
flutter build apk --release --dart-define=DAVIEWER_VERSION=0.7.0      # 需要 android/key.properties
flutter build macos --release --dart-define=DAVIEWER_VERSION=0.7.0
flutter build windows --release --dart-define=DAVIEWER_VERSION=0.7.0
```

示例中的 `0.7.0` 应替换为 `pubspec.yaml` 的版本号（不含 `+` 后的构建号）。
安装包版本与 Dart 环境变量分别设置；自动更新检查需要这个 Dart define，不能省略。
CI 的 `scripts/build-release` 从发布版本传入该值。

Android release 构建需要上传密钥库与 `android/key.properties`，缺少配置时构建会失败。CI 使用 `KEYSTORE_B64` 与 `KEYSTORE_PROPERTIES`；PR 的 dry-run 在没有签名机密时可构建 debug APK，但该包不能作为正式发布包。

macOS 当前脚本执行 Flutter release 构建后压缩 `DAViewer.app`，没有导入稳定预览证书、Developer ID 签名或公证步骤。产物名保留 `macos-unsigned-preview`。本地 ad-hoc 签名或缺少 TeamIdentifier 属于环境限制；升级后的 Keychain 授权表现需实机验证，不能承诺签名身份连续性。

## 发布流程

双仓库改动先以固定 SDK SHA 或忽略的本地 path override 联合验证。
`SDK integration candidate` 验证 SDK 测试、文档与发布预检查，再运行应用全量测试
并构建三平台候选包。Windows/macOS 会实际启动 Release 程序，检查源码版本、
启动完成和离开 Splash；这不等于真实账号验收。正式发布前先确认 SDK 新版本
在 pub.dev 可用，再移除候选 override、更新最低依赖和锁文件并重跑下游验证。
构建脚本拒绝携带候选 Git override 的正式构建；三平台均记录准确源码 SHA。

`.github/workflows/release.yml` 调用 ReleaseGraph；`.release-policy.yml` 选择 release-please 版本管理、三平台构建、资产检查和保留策略。PR 执行 dry-run，`main` 推送、定时任务和手动触发进入发布流程。当前工作流没有 `v*` tag 推送触发器。

1. 通过 release-please 管理版本变更，核对 `pubspec.yaml` 与 `.release-please-manifest.json`。
2. 在 `.github/release-notes/<版本>.md` 中编写中文正文，包含「本次更新」。CI 检查当前 manifest 版本的文件是否存在并含中文。正文面向最终用户，每条一句话、控制在 4 条左右；不写根因分析、日志时间戳或内部组件名（文风细则见 `.github/release-notes/README.md`）。
3. 通过质量检查、构建和资产验证。发布前人工验收见 [发布门禁](release-gate.md)。
4. 发布后，脚本更新中英文下载页并触发 Pages 部署。`CHANGELOG.md` 与 `RELEASE_NOTES.md` 保留历史更新记录。

手动操作入口为 Actions → **Release** → Run workflow：

| 参数 | 用途 |
| --- | --- |
| `version` | 已有版本号；留空读取 manifest |
| `dry_run` | 构建和验证，不发布 |
| `force` | 重新执行已健康的版本 |
| `repair` | 修复当前不完整版本 |
| `stage` | 恢复阶段标签，默认 `all` |

发布资产名为 `DAViewer-v<版本>.apk`、`DAViewer-v<版本>-windows.zip` 和 `DAViewer-v<版本>-macos-unsigned-preview.zip`。正式发布通过资产核验后，ReleaseGraph 只保留最新稳定版的 GitHub Release，另保留一个预发布版和两个失败草稿。`retention.stable: 1` 需要 `retention.pruneStable: true` 才会清理旧稳定版。清理会移除旧 Release 页面及附件，但不会删除 Git tag、提交或仓库内的版本说明。发布后用 GitHub Releases 列表复核只剩一个稳定版；下载页已更新不代表清理完成。

## 构建代理

构建工具的代理与应用内代理分开配置。以下命令中的 `7890` 和 `7892` 都是示例，请替换成代理软件显示的 HTTP/Mixed 端口。

Bash / zsh：

```bash
export http_proxy=http://127.0.0.1:7890
export https_proxy=http://127.0.0.1:7890
export no_proxy=localhost,127.0.0.1
flutter pub get
```

PowerShell：

```powershell
$env:http_proxy = 'http://127.0.0.1:7890'
$env:https_proxy = 'http://127.0.0.1:7890'
$env:no_proxy = 'localhost,127.0.0.1'
flutter pub get
```

Gradle 在 JVM 中运行。Android 工具链下载需要代理时，显式设置 JVM 代理属性：

```bash
export GRADLE_OPTS="-Dhttp.proxyHost=127.0.0.1 -Dhttp.proxyPort=7892 -Dhttps.proxyHost=127.0.0.1 -Dhttps.proxyPort=7892"
flutter build apk --debug
```

```powershell
$env:GRADLE_OPTS = '-Dhttp.proxyHost=127.0.0.1 -Dhttp.proxyPort=7892 -Dhttps.proxyHost=127.0.0.1 -Dhttps.proxyPort=7892'
flutter build apk --debug
```
