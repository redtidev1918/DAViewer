# REG-030: Android third-party sign-in and Web Session handoff

**Date:** 2026-12-10  
**Platform:** Android  

**Evidence:** Partial. Callback and session handoff defects reproduced by host tests. Android return-page rendering and Issue #156 remain unverified on the candidate.

**Related report:** [Issue #156](https://github.com/redtidev1918/DAViewer/issues/156)


## Android account mismatch after cookie expiry

**2026-12-31 — Partial.** The owner had an existing native OAuth account.
The website session later expired. After Google returned, the official API
was still authenticated and the WebView found a signed-in website identity.
The host rejected that identity with `identity_mismatch`. Home started a
new recommendation request, but it correctly refused to fetch without
same-account verification. This is not evidence of a failed Google popup,
a missing Home refresh, or a failure of the official OAuth channel.

The embedded login screen now explains the account conflict where it occurs.
The user can reopen the website login with the OAuth account unchanged, or
explicitly choose to switch, which runs normal app sign-out then starts
a fresh authorization in the same screen. The user can also dismiss the
choice without losing their existing app session. Foreign cookies cannot
refresh the feed, and the wrong-account report cannot close the login screen. The existing host-side regression fixture changes only the reported
identity; it is not a new captured website protocol fixture. Android
acceptance still needs the original retained-account sequence: expire the
web session, choose another identity, then retry with the original identity
and confirm that the personalized feed loads after verification and restart.

A separate Home regression showed that a session recovery signal could arrive
before an earlier first-page request had finished failing. The feed now
retries once after that request settles, and still ignores overlapping
refreshes. Stale recommendations also refresh in place when the tab is
visible and near the top. Fresh, hidden, or actively scrolled lists are left
alone. Tests control the clock and request completion; no network result is
used as a substitute for device evidence.

## Embedded login candidate, 2026-12-19

The system browser experiment below was retired. The current candidate
uses the embedded session for authorization and verification. Check the
specific social XHR and the post-authorization homepage separately. Only
the latter can trigger the homepage verification action. Acceptance requires
the [personalized feed and restart checks](../release-gate.md).

## Android browser recovery candidate, 2026-12-19

The previous isolated debug APK `reg030-074-browser4` is ARM64 only,
`app.daviewer.reg030`, 0.7.4+243. APK SHA-256
`54a45eee4b5a7d30d73c78ff23d1b35702f73bf53d02f2ca7ac25586eb296906`.
Its signing certificate matches the earlier candidates. All 136 Dart
sources and the lockfile matched the build inputs. The package contains
13 registered plugins, the callback intent and the exact SDK coordinator,
PKCE and Dart OAuth grant sources documented in
[the joint test record](031-windows-login.md#browser-first-candidate).
The Android widget test exercises direct browser authorization before
WebView creation, one native return and a same-account web check.
ADB listed no devices. No install, real login, 403 comparison, personalized
feed or force-stop recovery was verified on Android.

**Partial.** The original report shows provider redirects ending in a cancelled
transaction. The later 403 evidence comes from the separate 2026-12-10
device run below. A shared cause has not been established.

That Android candidate offered browser authorization during a live embedded transaction,
including while a popup stalls. A specific notice requires an HTTP 403 on the
observed HTTPS DeviantArt social sign-in subresource in its official opener.
Other challenges retain normal handling. Handoff reuses the original DAKit
request and PKCE listener. A failed launch can be retried. Neither a duplicate
tap nor the completion of a replaced launch can take the next transaction.
Browser cookies stay separate. The user can complete website verification
in the app for the same account, including through a user-initiated popup.

The Android widget regression failed on the old UI. The new host tests cover
the observed rejection, retry, native return, one exchange, one home load,
web-only login and same-account Cookie persistence before the first feed.
They use synthetic endpoint results. No live provider acceptance is inferred.

The isolated ARM64 debug build `reg030-074-browser1` uses `app.daviewer.reg030`,
0.7.4+243, base `67bffb5` plus working changes. APK SHA-256
`71ae75ed351c8257f64652f7d8a72e7f9fa020580414781872ae3ca714879779`.
Signature matched the earlier debug candidate. DEX inspection found the
generated registrant with 13 plugins. No Android device was connected.

The updated `reg030-074-browser3` ARM64 debug APK uses the same independent
ID and signing certificate. SHA-256
`15f4312effe8d5d6e6ea0618a54c6f6fe746c264487db51f381ac00670b74e3e`.
All 137 Dart source files matched the final worktree. The compiled app
contains the browser action and guidance to use the original sign-up method.
The manifest receives `dakit://oauth/callback` on the exported singleTop
activity. The launcher uses VIEW and the registrant contains 13 plugins.
No connected Android device was available for a live return.

Retest with the same Google account. Select the candidate if Android offers
multiple protocol handlers. Verify one accepted return and retained OAuth,
then separately verify website identity, persisted cookies, personalized feed
and force-stop recovery. If the provider still rejects sign-in, record the
stage and status only. Android Verified and Original Incident Verified remain
pending.

## Summary

Two related but distinct symptoms are now recorded:

1. The repository owner clarified the exact white-screen point: Google account selection and authorization complete; the screen turns white when the flow returns to the DeviantArt page inside the Android WebView. This is not a report of the Google account-picker page itself being blank.
2. The owner-provided Android diagnostic export records an OAuth login that completed successfully while the website session was not established during that same login-screen visit. Reopening the embedded WebView later established and persisted the website session.

Treat the return-page white screen and the missing first-visit Web Session as related observations, not one proven root cause. The diagnostic trace shows that OAuth callback handling and token exchange can succeed while the final DeviantArt page/session handoff remains incomplete.

## Evidence A: Issue #156 report

The original reporter used DAViewer 0.7.2 on Android. Their log records repeated Google sign-in redirects, including:

- `/v3/signin/accountchooser`
- `/signin/oauth/v3/consent`
- `/ServiceLogin` and `/InteractiveLogin`
- `/gsi/transform`

The WebView repeatedly classified pages as `page_uninitialized` with no CSRF token. A later authorization attempt traversed DeviantArt and provider routes but did not record a successful callback; the pending transaction was eventually reported as `oauth.transaction.cancelled`.

The reporter subsequently supplied this concrete failure:

`https://www.deviantart.com/oauth2/authorize?... ` failed to load with `net::ERR_CONNECTION_CLOSED`.

This is a Chromium navigation/network error. It is not equivalent to a user cancelling OAuth, and the available evidence does not identify whether the connection was closed by the network, proxy, TLS path, upstream, or WebView-specific behavior.

## Evidence B: owner reproduction and 2026-12-10 diagnostic export

The owner separately confirmed that Google sign-in can show a white screen on the current Android setup.

The uploaded diagnostic export records the following sequence (sensitive identity values are redacted):

### First login-screen visit

- The visible WebView initially observed an explicit anonymous page.
- The Web Session observer reached its deadline before the OAuth callback arrived.
- The WebView subsequently loaded `/oauth2/authorize`.
- The callback was received and validated: `oauth.callback.validated`.
- Token exchange completed and the OAuth session was securely saved.
- `user/whoami` returned HTTP 200 and the account profile loaded; global OAuth state became `signedIn`.
- The callback handler initiated a navigation back to DeviantArt `/`; the trace records `load stop path=/` and a successful challenge check, but contains no subsequent `verified_identity`/CSRF report before the user manually closed the login screen.
- The login screen remained open until the user manually closed it.
- Web Session state remained `unverified`; the next check logged `restore skipped reason=no_persisted_cookies`.
- The personalized feed request was blocked with `dakit:authentication:web.session.unavailable`.

This establishes that OAuth success does not guarantee that the website Cookie/CSRF session was captured or persisted in the same visit.

### Subsequent WebView visit

- A later visit opened the embedded WebView while OAuth was already signed in.
- The page was classified as `verified_identity`, with CSRF present.
- The app reported the web session and persisted a snapshot containing seven cookies.
- Web Session state transitioned to `healthy`.
- The first feed transport returned 24 items but was discarded as `credentials_changed`.
- A subsequent user refresh was accepted with 24 items.

This demonstrates recovery after reopening the WebView, but it is not evidence that the first-login flow is correct or that all devices/providers behave the same way.

## Confirmed facts vs. hypotheses

### Confirmed

- Google account selection and authorization complete, but the return to the DeviantArt page in the Android WebView becomes white; this exact stage was clarified by the repository owner.
- Google sign-in white screen is reproducible by the repository owner on Android.
- Issue #156 contains an Android `ERR_CONNECTION_CLOSED` failure while loading the DeviantArt OAuth authorization endpoint.
- The owner-provided trace contains a successful PKCE callback, token exchange, secure token save, and successful account API request.
- In that trace, the Web Session was not persisted on the first login-screen visit.
- Reopening the WebView later produced a verified identity, CSRF, a seven-cookie snapshot, a healthy Web Session, and a successful personalized-feed response.
- The initial feed response was discarded during a credential change; a later explicit refresh was accepted.

### Not yet established

- Whether the return-page white screen is caused by callback navigation, duplicate callback handling, a failed/blank DeviantArt home document, WebView rendering, cookie policy, proxy/TLS/network behavior, or a combination.
- Whether `ERR_CONNECTION_CLOSED` and the Google white screen share the same root cause.
- Whether the observer deadline directly caused the missing Cookie snapshot. The timing is suspicious, but causality requires code-path instrumentation and a controlled reproduction.
- Why the first feed response was discarded as `credentials_changed`, and whether that discard is expected for an unverified credential rotation or unnecessarily loses a valid response.

## Investigation targets

1. **Android WebView navigation diagnostics**
   - Add/verify main-frame `onReceivedError` and `onReceivedHttpError` handling.
   - Record error code, description, request host/path, main-frame flag, HTTP status, navigation sequence, and WebView version.
   - Do not log full OAuth URLs, query strings, authorization codes, state, cookies, CSRF values, or tokens.
   - Distinguish main-frame failure from subresource failure; do not automatically retry provider challenges.

2. **Google/provider page rendering**
   - Reproduce with the same device, Android System WebView version, network, and proxy settings.
   - Record the last successful navigation and first failed/blank navigation.
   - Compare with Chrome on the same device and network to separate general connectivity from embedded-WebView behavior.
   - Inspect third-party-cookie settings and provider-required navigation behavior without bypassing provider security checks.

3. **OAuth callback and return-page navigation**
   - Trace the callback URI through `shouldOverrideUrlLoading`, `onLoadStart`, and `onUpdateVisitedHistory`; confirm a single callback delivery and a single return-to-home navigation.
   - Baseline `_handlePossibleOAuthCallback` dispatched the same callback and loaded `/` from each matching navigation hook. See the host reproduction below.
   - Capture whether the final `/` document actually renders, not just whether `onLoadStop` fires; inspect main-frame errors, HTTP errors, page title/DOM readiness, and a redacted screenshot at the white-screen point.
   - Trace observer start/deadline/dispose/restart around provider redirects and OAuth callback completion.
   - Ensure OAuth completion triggers a bounded resample of the final DeviantArt page after account identity is available, including when the previous observer deadline fired during provider navigation.
   - Ensure the login screen does not close or report full sign-in completion solely because OAuth is signed in.
   - Preserve OAuth credentials when Web Session observation is inconclusive.

4. **Cookie persistence and account binding**
   - Verify the same WebView cookie store is used through provider redirects and callback-to-home navigation.
   - Verify cookie capture occurs only after a trusted signed-in page identity and CSRF are available.
   - Preserve strict OAuth/Web username matching and account-epoch guards.

5. **Feed request adoption**
   - Audit the `credentials_changed` discard after the first verified Web Session.
   - Only adopt an in-flight response across credential rotation when the existing same-account/session-generation policy proves it safe; do not weaken identity or stale-response guards.

## Acceptance criteria

- Google sign-in renders and completes on supported Android devices without a blank provider page.
- DeviantArt, Google, Apple, and Facebook provider paths are tested separately where offered by the official page.
- One successful first-time sign-in establishes both OAuth and Web Session, including a verified identity, CSRF, and persisted Cookie snapshot, without requiring the user to reopen the login screen.
- OAuth success with unavailable Web Session remains a recoverable partial state and never masquerades as complete website-session success.
- A verified same-account session can initialize the personalized feed without an avoidable first-request discard; stale or cross-account responses remain rejected.
- Main-frame network errors and HTTP errors are diagnosable without leaking OAuth or session secrets.
- Tests cover observer deadline during provider navigation, OAuth callback after observer timeout, account-load completion resampling, WebView recreation, retry/cancel, and cookie persistence.
- Android real-device acceptance records device model, Android version, Android System WebView version, app build revision, provider, network/proxy conditions, and exported redacted logs.

## Host reproduction and repair

- Baseline `46938a1707760a93380d95f7ccac2c3b3a74282d` loaded `/` when the regression injected a previous authorization state through the visited-history hook. DAKit rejected that URI with `oauth.callback.state_mismatch` before the legitimate callback could be delivered. A separate baseline replay of the same valid callback through the three hooks produced three home loads.
- DAKit API 1.2.0 `OAuthAuthorizationCoordinator._nextCallback` selects the first URI matching the redirect. The subsequent PKCE validator checks transaction expiry, redirect, state, provider error and code. DAViewer now admits only the current launch state to either live callback channel and claims it once, before DAKit selects a URI. An initial native link is admitted only when it matches the persisted pending state. The SDK still validates and exchanges the admitted callback.
- The embedded login receives one return-home event for the accepted callback, including when native delivery wins. Callbacks on an abandoned controller or route cannot navigate the current WebView. Renderer recreation restores the route's current phase. Explicit home retry does not replay the callback or exchange another token.
- The callback opens a fresh observation window for the return document. Account load re-samples the document. A stalled read from an expired observation window cannot block the new window or publish into it. Login finishes after same-account page identity, CSRF and the secure Cookie snapshot are available. The synchronization indicator sits above the WebView, leaving the returned page visible.
- The pinned Android plugin is `flutter_inappwebview_android` 1.1.3 via `flutter_inappwebview` 6.1.5. Its default settings enable third-party cookies and DOM storage. The Android navigation client sends main-frame policy decisions through the plugin channel and uses `regexToCancelSubFramesLoading` for native subframe cancellation. DAViewer now records main-frame versus subresource errors, HTTP status, renderer exits, visible commits and sanitized return-document readiness. Interactive 403, 429 and 503 responses remain displayable. No provider security settings were disabled.
- RFY still requires a healthy session and applies the existing account, generation and credential ownership checks. An unverified cookie rotation can still legitimately return `credentials_changed`. The original discard cannot be classified further without a trace of the credential verification and rotation on the affected device.

## Local verification

- Flutter 3.47.1 / Dart 3.13.1. Format passed for 245 files, analyze reported no issues, 231 focused tests passed and all 664 tests passed with `DAVIEWER_VERSION=0.7.2`.
- Focused coverage includes native and embedded callback ordering with the real DAKit PKCE coordinator, abandonment, cold-start state ownership, synthetic provider redirects outliving the original observer, stale asynchronous reads, account-ready re-sampling, missing Cookie recovery, a native main-frame error versus a subresource error, retry, renderer recreation, and one accepted initial RFY. Existing store and request ownership tests cover retained snapshots, identity mismatch and credential turnover.
- Windows plugin registration requires Developer Mode for symlinks. Dependency resolution produced the locked package configuration, and the analyzer and tests ran against it with `--no-pub`.

## Current disposition

Keep [Issue #156](https://github.com/redtidev1918/DAViewer/issues/156) open pending the original reporter's path. The host reproduction demonstrates callback misrouting and redundant navigation. Device evidence is required to attribute the return-page white screen or `/oauth2/authorize` connection closure to either defect.

## Android candidate and device evidence

| Item | Observed value |
| --- | --- |
| Source commit | `af9e91ad4a3dcc012c1de2d828192c905d053c95` |
| APK | `DAViewer-REG030-0.7.2-af9e91a-arm64-debug-r2.apk` |
| Package | `app.daviewer.reg030`, `0.7.2` / version code `241`, `arm64-v8a`, debuggable |
| APK SHA-256 | `1ea10cf9f26a68e52a3748a40292dd10315db886e0402bffc997b29d04ad5b90` |
| Verified signing certificate SHA-256 | `77a889015d397b06521984211a476254f92d272c9e600ce891556db17be67222` (Android Debug) |
| Connected physical device | `2604FRK1EC`, Android 17 / API 37, Android System WebView `158.0.8127.92`, Chrome `158.0.8127.107` |
| Device network | Cellular transport. Android global HTTP proxy was unset before launch. During the Google attempt the phone showed VPN active and the app detected a proxy. Chrome comparison remains pending. |

The isolated build used an app ID suffix, a distinct launcher label, and ARM64-only native packaging. Gradle downloads failed repeatedly on host TLS and read timeouts. The successful build used the source-locked dependencies, a loopback artifact relay, and locally staged engine/compiler artifacts checked against the upstream object hashes. The repo's Android build configuration and release signing setup were left intact.

The first ADB install returned `INSTALL_FAILED_USER_RESTRICTED: Install canceled by user`. After the owner allowed USB installation, the candidate installed alongside the released app. The first APK (`bdf0a4e45c057cceba90953bda374881ed9d17763da1eeaf8ba0ed590cb43ee2`) exited before the login page with native `SIGSEGV` in `libdartjni.so`. The device logged `ClassNotFoundException` for `io.flutter.plugins.GeneratedPluginRegistrant` immediately before the JNI initialization failure. The Windows plugin-registration step had produced a Dart registrant and resolved dependencies, while the isolated Android build lacked the generated Java registrant. The isolated rebuild included that registrant for the same locked Android plugin set and verified its presence in the APK dex. The replacement installed over the candidate package and reached `/web-login` with `oauth=signedOut`, `restore skipped reason=no_persisted_cookies`, and the expected `buildRevision`. The production package remained installed.

The owner reached Google two-step verification and reported a white screen on return with the r2 APK. DAViewer dispatched `/oauth2/authorize` to the embedded controller at 16:58:33, then logged the observer deadline. It recorded neither navigation-hook events nor an accepted callback during the return. Inspection of the locked `flutter_inappwebview_android` source showed that it creates one Dart wrapper for `onWebViewCreated` and a separate wrapper for navigation events around the same platform controller. This candidate compared the wrappers by identity and dropped events from the second wrapper. The synthetic WebView host was adjusted to use two wrappers as Android does. On the r2 source it lost embedded callback delivery and timed out waiting to close. Comparing the underlying platform controller preserves the rejection of events from a replaced WebView. The wrapper comparison was introduced in the candidate and the trace does not identify the original 0.7.2 white-screen mechanism.

### Replacement with platform controller identity

- Source `845b526b17a5e641ac4f01c07d7f9cabf6a3278c`, `DAViewer-REG030-0.7.2-845b526-arm64-debug.apk`, APK SHA-256 `d504a31f848428cbd0c92acbd517fe548ca57be18e0848701c4d87b116d4980f`. The package, version, ABI and debug certificate match the table above. DEX inspection again confirmed that the Java plugin registrant is present.
- Format and analyze passed on the replacement source. All 231 focused tests and all 664 full-suite tests passed with `DAVIEWER_VERSION=0.7.2`. The two-wrapper fixture checks that the embedded callback reaches DAKit and that a replaced platform controller still loses ownership.
- `adb install -r` succeeded for `app.daviewer.reg030`. The device still lists `app.daviewer`. The candidate logged the matching build revision, started signed out without persisted cookies, and then reported Android main-frame start, stop and visible-commit events during the initial DeviantArt navigation.

### Google return in the replacement

- The owner completed Google verification and reported another white content area at 17:25. The native toolbar and login hint remained visible in the owner’s screenshot. The device logged Google consent followed by `accounts.google.com/gsi/transform` at 17:25:20–22. The main-frame start, stop and commit-visible events reached DAViewer, confirming platform controller ownership on this run.
- Before the screenshot, a `signaler-pa.googleapis.com` subresource reported `ERR_CONNECTION_CLOSED` and later `ERR_FAILED`. The trace records no main-frame DeviantArt return after `/gsi/transform`, accepted `dakit://oauth/callback`, token exchange/save, verified Web identity, Cookie snapshot or accepted RFY. The transport error is insufficient to attribute the blank page to the failed subresource. The attempt did not reach the DAViewer credential persistence stages.
- A local DevTools inspection of the candidate's live DeviantArt `/join` document recorded Google's `/gsi/client` script and a Google iframe. The old Android settings left native multiple-window support off, so the browser had no separate WebView attached to the original opener. Google's integration documentation describes returning the identity response to the integrating website, and its setup documentation documents blank popups when inter-window communication fails. [Integration](https://developers.google.com/identity/gsi/web/guides/integrate) · [Setup](https://developers.google.com/identity/gsi/web/guides/get-google-api-clientid)

### Native popup candidate and DeviantArt social sign-in rejection

- Source `8a5133e9201b1de52c2605af94dcfa9723f4c6c4`, `DAViewer-REG030-0.7.2-8a5133e-arm64-debug.apk`, APK SHA-256 `2425138b49e75f2d27ff2ca2ab0a43565b0c8e27e08e117731f0d8d1b310705b`. The package, version, ABI and debug certificate match the table above. The DEX contains the Java plugin registrant. `adb install -r` succeeded for the candidate and the production package remained installed.
- On Android, a user-initiated sign-in popup now uses the plugin's `windowId`, keeps the original DeviantArt view alive, and shares the existing PKCE callback claim. The popup regression failed on the previous source because the widget had no window-creation handler. On the new source, it checks that the opener stays mounted, the native child attaches to the correct window, and a valid callback from the child closes it and navigates home once. Format passed for 246 files, analyze found no issues, all 232 focused tests and all 665 full-suite tests passed with `DAVIEWER_VERSION=0.7.2`.
- On 2026-12-10 at 17:50 and 17:51 local time, the owner completed Google verification. The candidate recorded `/gsi/transform` in a native child, the child closed, and a DeviantArt subresource returned HTTP 403 on each attempt. Same-origin Resource Timing in the retained DeviantArt opener reported an XMLHttpRequest to `www.deviantart.com/_puppy/dasignupsignin/signin_social` with status 403. The first attempt returned visible DeviantArt content that the observer classified as `explicit_anonymous`. This evidence records the request path, status and initiator only.
- The owner subsequently confirmed that after Google verification, the DAViewer candidate displayed “Use your username and password to log in to this account.” This user-reported message shows that the DeviantArt page presented password login. It does not identify the server's reason for rejecting social sign-in.
- The current device attempts stopped before any accepted DAViewer OAuth callback, verified Web Session, Cookie snapshot or accepted personalized feed. The reason for the 403 remains unknown. A same-device Chrome comparison, first successful sign-in, force-stop and retained-session restart, CI, and release verification were not run. Android Verified and Original Incident Verified remain pending.

### Version history

- The `v0.2.137` tag contains Android native popup creation and attachment. Commit `b9785d3` on 2026-08-25 removed those handlers and enabled settings as part of the browser sign-in change. `v0.2.138` is the earliest tag containing that commit and lacks the handlers. The corresponding change in the first-parent history of `v0.7.2` is `2b02cce`. This identifies when the popup capability was removed. There is no device evidence establishing a last-known-good Google login or the first version to receive the current 403.
- The login screen, app OAuth code and runtime entry points are unchanged between `v0.7.0` and `v0.7.2`. Both tags pin `flutter_inappwebview` 6.1.5 and `flutter_inappwebview_android` 1.1.3. Those facts do not establish which release first exposed the incident or whether Android System WebView or DeviantArt behavior changed independently.

### 0.7.3 release decision

- The owner authorized proceeding with 0.7.3 after the merge of PR #157 (`399de20`), with the known Google sign-in HTTP 403 disclosed in `.github/release-notes/0.7.3.md`. Android Verified and Original Incident Verified remain pending, and Issue #156 stays open.

### 0.7.3 release verification

- **Release Verified.** The version PR passed analysis, the app and SDK test suites, branch contract, and Android, Windows and macOS builds. The production release workflow built and published `v0.7.3` from `0ca4ae2f5919d2fdad8acbd8a45273d7025890b6`. The published dependency lock uses hosted DAKit API 1.2.0, Core 2.0.0, Flutter 1.1.0 and Web 0.3.1. [Version PR](https://github.com/redtidev1918/DAViewer/pull/158) · [Release run](https://github.com/redtidev1918/DAViewer/actions/runs/48527048063)
- The public release contains three platform packages, `SHA256SUMS` and `RELEASE-METADATA.json`. Each package's GitHub SHA-256 digest matches both manifests. The release body includes the Google sign-in HTTP 403 and references the still-open issue. Both deployed download pages returned HTTP 200 and linked to the three `v0.7.3` packages. [Release](https://github.com/redtidev1918/DAViewer/releases/tag/v0.7.3) · [中文下载页](https://redtidev1918.github.io/DAViewer/download.html) · [English download page](https://redtidev1918.github.io/DAViewer/en/download.html)
- The Android device evidence above comes from the isolated debug candidate. Production APK sign-in, session persistence, feed, restart and same-device Chrome comparison were not tested during the release.
