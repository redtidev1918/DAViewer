# REG-031 · Windows login page and return to the original window

**Evidence** — Verified for both reported user flows on v0.7.5, 2026-12-20. The [page failure](https://github.com/redtidev1918/DAViewer/issues/164)
and [callback failure](https://github.com/redtidev1918/DAViewer/issues/165)
were reported on Windows 11 x64 with DAViewer 0.7.4+243 (`829b9fc`) and
WebView2 159.0.4402.55. Local baseline `67bffb5` has identical app and runner
sources and dependency lockfile. See the [reporter's retest](#reporter-retest)
for the scope of the v0.7.5 verification.

## Embedded session and personalized feed

### Windows candidate 6 on 2026-12-19

The x64 archive `DAViewer-0.7.4-win-login.6-x64.zip` has SHA-256
`ae831f7aa7e2f0bbfbe1bae91967d73be4d207cb24eee051e6667c8009e678fd`.
All 24 extracted files matched. The running app reported
`402e7af-win031-r6-308629ca57b1`. The prefix identifies the base commit,
and the suffix identifies the modified build inputs. The system proxy
was enabled. All four activation cases below passed against these DLLs.

On the first launch, the saved OAuth session from candidate 5 restored
and the account loaded at 17:13:10 local time. There was no saved web
snapshot. The cookie store reported anonymous. At 17:24:09 the initial
recommendation request was queued and failed before a network attempt.
No new HTTP status was observed for that request. No first page was
accepted. This is a baseline without a website session. It cannot
validate persistence or recovery of a newly established session.

The visible WebView2 created its controller on both attempts, at 17:27:18
and 17:27:24. Both attempts reached an HTTP 403 for the main-frame home
document. The first closed via Done. On the second attempt the tester's
screenshot and the accessibility tree showed the homepage-specific 403
notice and **Verify session**. Selecting it at 17:28:00 opened the official
Log In form in the existing controller. The observer reported an anonymous
page with CSRF present at 17:28:02. No second OAuth grant was started.
This verifies the manual navigation out of the CloudFront error page.
It does not verify an authenticated session.

At 17:38:15 the main document navigated back to the homepage. Done at
17:38:17 closed it before a load stop or a verified identity was recorded.
At 17:40:00 the local check had no saved snapshot. Opening the same page
again required no credentials. At 17:40:30 the observer verified the same
account as OAuth, persisted six cookies and closed via `login_completed`.
The login history showed a successful save.

The initial RFY request at 17:43:06 and one manual retry at 17:43:52 each
returned 24 works. Both were discarded with `credentials_changed`. The
generic-fallback signal differed across these two failures. At 17:45:30
the restore check found no missing cookies. The server then reported a
signed-in identity (HTTP 200), but the app discarded that observation as
`credentials-superseded`. The recommendation tab showed an error. The
owner required a working feed before the restart check, so candidate 6
was not restarted. No raw cookies, usernames or OAuth responses are retained
in this record.

### Windows candidate 7

On 2026-12-19 an offline WebView2 159.0.4402.55 probe used a fresh profile
and six synthetic cookies on `sample.invalid`. It called CDP
`Network.getCookies` 25 times as flutter_inappwebview_windows 0.6.0 does.
The records were identical after sorting, but there were eight orders and
20 changes of order in 24 consecutive comparisons. This alone reproduces
the two failures above. The sixth candidate did not log enough to exclude
a simultaneous value change. Both the verifier and the feed now use the
same stable serialization. Different names sort consistently, while entries
with the same name retain their order. Real changes are still rejected
unless verified. See [RFC 6265 section 4.2.2](https://www.rfc-editor.org/rfc/rfc6265#section-4.2.2).

A second offline profile returned `expires=1797760068` for a synthetic
cookie set to expire in one day and `expires=-1` for a session cookie.
These are [CDP expiry semantics](https://github.com/ChromeDevTools/devtools-protocol/blob/master/pdl/domains/Network.pdl#L560-L572).
The plugin passes epoch seconds through on read but divides milliseconds
by 1000 on write. Candidate 7 corrects the read and recognizes the old
Windows date encoding in local snapshots. Imported data and other platforms
do not use the snapshot correction. Expired cookies remain ineligible for
restore, and the OAuth owner check still gates injection.

The Windows login test reproduced Done closing the homepage before loading
finished. Done now waits for the existing observer on the official homepage.
The user can leave explicitly. The test checks Done both before load stop
and during a pending identity read, followed by one automatic close, cookie
storage and one personalized request.

#### Windows x64 verification on 2026-12-19

The extracted `DAViewer-0.7.4-win-login.7-x64.zip` matched all 24 files.
The archive SHA-256 was
`843ec37edd327424b0c09d6b5154507fca9a1fa80d579872a9503ce90294c052`.
The binary reported `402e7af-win031-r7-8f3fbf9962d8`. The fingerprint
matched the modified app inputs and the build directory. The SDK was
the same `5bf4aab` as candidate 5. The system proxy remained enabled.
Local formatting, analysis, 348 focused tests and 705 full tests passed
with the manifest version 0.7.4.

| Local time | Observation |
| --- | --- |
| 17:51:57–17:52:00 | A fresh candidate directory restored the existing OAuth account and six saved cookies. The server reported signed in (200), the verifier reported healthy and the account owners matched. The first live recommendation request was accepted with 24 items and no degradation. The recommendation tab exposed eight artwork images in the window's accessibility tree. |
| 17:56:59–17:57:01 | The follow-up check found all six cookies present. The server confirmed sign-in again and the snapshot was saved. |
| 18:00:28–18:00:30 | After the previous process had exited, a new process restored the account and six cookies. The verifier again reported the same signed-in identity and a healthy session. A new network request returned 24 items. It passed validation, reached the first page and was cached. No login page or new grant was needed. |

Evidence comes from the two build-specific application logs and the API
and web login histories in the Windows application data directory. Only
counts, times and verification outcomes are recorded here. The cursor
signal changed from `genericFallback=true` to `false`. Both requests
were accepted with `degraded=false` and `personalization=unknown`.
This verifies authenticated recommendation delivery. The server's ranking
is not observable from that signal (see [authentication](../authentication.md)).
The second window was not inspected after restart. Scrolling, a new grant
and clicking Done during verification were not replayed on candidate 7.
The native grant, cookie save and restart were exercised across candidates
5, 6 and 7 respectively. The reporter's later release retest is recorded below.

### Published SDK

The application changes tested in candidate 7 are recorded in `4c5f6c0`.
[DAKit #54](https://github.com/redtidev1918/DAKit/pull/54) merged with the
same source tree as `5bf4aab`. [DAKit #55](https://github.com/redtidev1918/DAKit/pull/55)
changed the version and changelog only. The component tag `dakit_api-v1.2.1`
points to `d8d4fa08c6d9492735414b8f430bf7ca61fa4a61`. The
[publication run](https://github.com/redtidev1918/DAKit/actions/runs/50475114374)
published only the API package. On 2026-12-19 we compared all 18 library
files, the manifest and changelog in the [pub.dev package](https://pub.dev/packages/dakit_api/versions/1.2.1)
with that commit. The archive digest matched the application lockfile.
The hosted build uses no Git or path override for any SDK package.
The local Windows account evidence above applies to the candidate build.

### Release 0.7.5

**Release Verified** on 2026-12-19. [#166](https://github.com/redtidev1918/DAViewer/pull/166)
merged the fixes, hosted dependency and release notes before the
[version PR](https://github.com/redtidev1918/DAViewer/pull/167). The
annotated tag `v0.7.5` resolves to `1a5e42be8f7209ddaccc0354f3618b9b4d6fe2b8`
with version `0.7.5+244`. The release commit has the same tree as the
tested PR. SDK provenance is recorded [above](#published-sdk).

- Local Flutter 3.47.1 with the hosted lockfile passed 423 focused tests.
  On the release commit, `flutter pub get`, the format check (255 files),
  analysis and all 705 tests with `DAVIEWER_VERSION=0.7.5` passed.
- The [integration run](https://github.com/redtidev1918/DAViewer/actions/runs/50476719480)
  built all three candidates and checked Windows and macOS startup.
  [Release rehearsal](https://github.com/redtidev1918/DAViewer/actions/runs/50476719648),
  [main CI](https://github.com/redtidev1918/DAViewer/actions/runs/50477893614)
  and [publication](https://github.com/redtidev1918/DAViewer/actions/runs/50477893895) passed.
- Downloaded all five [release assets](https://github.com/redtidev1918/DAViewer/releases/tag/v0.7.5).
  All five digests matched GitHub. The APK and two ZIPs passed archive checks
  and matched both SHA256SUMS and RELEASE-METADATA.json. The Windows and
  macOS app binaries and all three APK architectures contained the release SHA.
  Both [Chinese](https://redtidev1918.github.io/DAViewer/download.html)
  and [English](https://redtidev1918.github.io/DAViewer/en/download.html)
  pages returned HTTP 200 with the new release and all five asset links
  after [deployment](https://github.com/redtidev1918/DAViewer/actions/runs/50479311619).

The owner authorized release with the reporter's environment and Google
sign-in still open. The maintainer's live Windows tests used the candidates
above. Google sign-in can still return 403. [REG-030](030-android-social-login-web-session-handoff.md)
remains Partial.

### Reporter retest

On 2026-12-20, the reporter tested the published v0.7.5 Windows ZIP on the
original machine with the FlClash system proxy enabled.

- **#164:** The ZIP's SHA-256 matched the release checksum. The login form
  appeared without a blank screen, and the log showed successful WebView
  controller creation and page loading. [Reporter confirmation](https://github.com/redtidev1918/DAViewer/issues/164#issuecomment-7877657307)
- **#165:** The embedded WebView received and validated the OAuth callback.
  The original window automatically opened the signed-in recommendation page
  and loaded recommendations. The external “Open DA Viewer” prompt did not
  appear, so this run did not exercise the native handoff through that prompt.
  [Reporter confirmation](https://github.com/redtidev1918/DAViewer/issues/165#issuecomment-7877657541)

Both issues were closed after the reporter confirmed the original user flows
worked. This release retest covered sign-in and recommendation loading.

### Implementation and regression tests

Candidate 6 keeps authorization and website verification inside the same
embedded profile. A missing login route cancels the grant. Native returns
still share the embedded transaction's single-use callback. The SDK pin is
unchanged from candidate 5. A 403 from the current main-frame homepage
ends the spinner and offers an explicit visit to `/users/login` using the
same profile and OAuth account. The app never automatically retries that
403. A different document, a subresource or a stale controller cannot
declare this failure. See the [device gate](../release-gate.md).

The first live feed request and the disk preview run concurrently. Two
tests in `artwork_feed_controller_test.dart` failed before the fix. A late
preview erased a failed verification, so becoming healthy did not trigger
`session_recovered`. It could also replace a successful empty response.
The controller now preserves the failure on the preview and treats a
successful empty response as final. A control with the preview arriving
first and both original failures now pass. The recovery cases each issue
one live retry. This is an application ordering issue. It requires no
change to DAKit's response parsing.

One full local test run saw a missing account in the renderer case after
token persistence. The widget test polled inside a real-time callback
while the widget continuations were paused. It now listens for the account
result while driving both queues, still requiring one exchange and the
expected account. Production timeouts are unchanged.

## Browser-first candidate

This experiment was retired after the authentication and feed results
below. Its browser chooser and launcher tests apply to candidate 5 only.

On 2026-12-19 the owner identified the stalled control as **Log In** on
the embedded DeviantArt page in Windows candidate 3. At 16:17:27 local
time, Refresh after the previous timeout reloaded the page and started
another authorization. At 16:17:46 the last main-frame navigation to
`/oauth2/authorize` reported `CONNECTION_ABORTED` with a previous source.
No accepted callback followed. At 16:22:27 the authorization timed out.
The screenshot showed both a page-load error and an unfinished login.
This does not identify a password error or establish an HTTP 403.

Candidate 5 uses [DAKit #54](https://github.com/redtidev1918/DAKit/pull/54)
at `5bf4aab34fa45b73dee1bfc90957b5c84e966460` and Dart `oauth2` 2.0.5.
The SDK test workspace also tested 2.0.3. The client uses the SDK's
system launcher and `app_links`. The initial choice starts no authorization
clock. The browser path can complete OAuth without opening a login WebView.
Once DAKit accepts the login, the app samples the home page in its own
WebView. Browser cookies stay separate.

Regressions reproduced a race between the app timeout and the SDK's
single-flight operation, a second click reloading the previous document,
and a lost logout-marker update on cold return. DAKit now owns the
five-minute callback deadline. Both layers check the unique transaction
state before consumption. A matching provider denial remains terminal.
Refresh after expiry starts one fresh grant. Closing the owning route
during persistence cancels the launch. A stale page cannot cancel a
newer owner. Tests cover browser-first, embedded fallback, delayed returns,
one exchange, one home load, account-bound cookie persistence, one
personalized request and a second startup after simulated cold return.

The Windows x64 local candidate uses diagnostic revision
`a95c3d2-win031-r5-0b58af9d186e` (base and build-input fingerprint).
ZIP SHA-256 `ccb93a57fd86cc0ba0d1a7205d140b2a863c153dbc3b88e55214c5132fbb4294`.
All 24 extracted files matched. The system proxy was enabled. At 16:44:30
the login route opened with the protocol registered to this binary and no
automatic grant. The first attempt stayed on the website and timed out at
16:50. The tester reported a stalled form with Google and independently
with a password account. No callback was observed on that attempt.

At 16:51:09 a new grant started. The original process observed one native
redirect at 16:51:11, validated it once, saved the OAuth session and loaded
the account by 16:51:12. This verifies the return step on this machine.
The new WebView2 profile loaded `/` and reported a main-frame HTTP 403 at
16:51:13. The displayed CloudFront error said the request was blocked.
The observer timed out. The tester closed the login view with Done at
16:51:35. Web history showed no saved snapshot and the first personalized
request failed. An OAuth success alone did not pass the device gate.

On the same network, anonymous requests through the configured proxy and
two isolated WebView2 profiles (default and project user agents) received
403 on `/` and 200 on `/users/login`. Chrome with existing site state could
display the homepage. This does not isolate egress, proxy rules, stored
website state or a server policy. It does not establish the cause of the
Android social sign-in 403. No cookies were copied between profiles.

## Local candidate run

On 2026-12-19, `0.7.4-win-login.1` used the local Windows snapshot before
the Android browser changes. Diagnostic revision `67bffb5-win031-8281ed9fc6e1`
identifies base plus source fingerprint. The Windows ZIP SHA-256 is
`fdf8cd4115f665617948b979fa2a42e783d18af02fbd3622e4809aa48f2f48fd`.
The extracted executable SHA-256 is
`ba3a18987f9364d697aff70620a8cec4147f9622042142830596d32434f83a0e`.

Flutter 3.47.1 with the locked dependencies produced Release AOT output.
The default Visual Studio 2026 build failed on code page 936 and an obsolete
coroutine header in plugins. Visual Studio 2022 with /utf-8 built the generated
CMake project and INSTALL target successfully. All 24 extracted files
matched the build output. The package was launched from the extracted ZIP.

- **Page** — Windows system proxy enabled (`ProxyEnable=1`), one controller,
  one embedded authorization and a completed load. The window displayed
  DeviantArt's Join form, social providers and the Log In link. No creation error.
- **Transport** — the current user's protocol handler resolved to this
  executable. A second invocation with the report's synthetic mismatched
  callback exited with code 0 in 82 ms. The original instance logged one
  native redirect, zero accepted callbacks and zero exchanges. Its controller
  count remained one. This establishes transport and rejection only.
- **Pending** — a successful real authorization, verified Web Session,
  personalized recommendations, retained restart and the reporter's own
  machine. No permanent proxy setting was changed.

## Google sign-in attempt on the candidate

**Partial, 2026-12-19 local time.** The single native redirect at 15:26:08
was the transport probe above. Starting at 15:27:08 the user navigated to
Google. The last completed loads at 15:28:05 and 15:28:11 were on
`myaccount.google.com`. There was no subsequent DeviantArt navigation,
accepted OAuth callback, token exchange or token save. The web verification
history had no success and the snapshot save status was unknown. No RFY
request or accepted personalized result was logged. WebView cookie contents
were not inspected. No HTTP 403 was logged in this attempt.

At 15:28:22 Windows captured a crash in the same process. The executable
path, PID and module timestamps matched the candidate. Minidump metadata
reports a read access violation (`0xc0000005`) in
`flutter_inappwebview_windows_plugin.dll` at module offset `0x7afe5`.
The user confirmed they had not closed the window. Keep the dump private.

## Permission crash and provider window

On 2026-12-19 the local dump's exception stack led from the Flutter platform
message reply into the Windows plugin. Relinking the preserved Release
objects with a linker map reproduced the original DLL's entire `.text`
section (SHA-256 `7024d57c221398c55943c71c7039fcdfb89fff7c60a50b9109c28bc7ea40763e`).
The fault is in `PermissionRequestCallback::decodeResult` in
`windows/in_app_webview/webview_channel_delegate.cpp` in
`flutter_inappwebview_windows` 0.6.0. The instruction reads the type tag
at offset 0x40 of a null result. The permission kind is unknown.

With no Dart permission handler, a null success response reaches the native
decoder before it can deny the request. An isolated StandardMethodCodec
probe using the Release objects confirmed the null pointer and decoded
an explicit denial with an empty resource list. The login WebView, its child
and the headless session probe now all send that denial on Windows. No
device permission is granted. Other platforms keep their handlers.

Separately, the same plugin's `NewWindowRequested` fallback loads the
requested URL in the opener when Dart does not accept a new window.
The login screen now attaches an eligible user-initiated popup using its
native window ID and the same environment. The original page stays mounted.
The earlier run did not record a popup request, so this mechanism remains
unconfirmed for the Google account-page detour. Check the real provider
return and the subsequent OAuth redirect separately.

## Second Windows candidate

The local `0.7.4-win-login.2` x64 build on 2026-12-19 uses diagnostic
revision `67bffb5-win031-r2-d214a4b983d6`. ZIP SHA-256
`923c0eb3d8af43e00979acfa46cf597a69e52552a018e6bdf9c7f504018dd23d`.
Executable SHA-256
`d7bda2723d976e9e4b6ff442eb2d13154c2c76161706235d712190851558581e`.
All 24 extracted files matched the build output.

- **Isolated test** — a separate Flutter host with a fresh WebView2 profile
  served two loopback pages. Flutter mouse input on a button opened a native
  child with `hasGesture=true`. The child saw its opener, requested
  geolocation, received permission denied, wrote a test result back to the
  parent and closed. The host exited normally. It used the app permission
  handler and locked plugin with no accounts or protocol registration.
  The packaged build uses the original app entry point and runner.
- **Candidate** — with the Windows system proxy enabled, the extracted
  executable registered the callback protocol, opened one controller and
  rendered the official form at 15:42:25. The user's Google click at
  15:42:33 was marked as a gesture. The child opened and loaded the Google
  page at 15:42:35. No synthetic callback was injected during this attempt.
- **Real provider return, Partial** — the initial visible page observation
  ended at 15:42:41. At 15:43:07 the Google return page reported
  `opener=true` and the child closed. The original process remained alive
  and the original page still displayed the Join form with its Log In link.
  There was no subsequent main-frame load or accepted OAuth callback in the
  observed interval through 15:44:06. No token exchange, verified web
  session, persisted snapshot or personalized feed was observed. This does
  not establish whether Google delivered an identity to the site. It also
  does not establish a 403. The Windows plugin reports HTTP navigation
  errors in `NavigationCompleted`, which cannot prove the result of a social
  sign-in XHR. Closing a child alone does not restart page observation.
  Record the site response status and parent page state on return before
  inferring a cause. Keep authorization and cookie values out of logs.
- **Browser identity** — both test folders use separate default WebView2
  profiles beside the executable. Tests across folders cannot establish
  retention. Repeat in the same folder without explicit logout. A switch of
  manual proxy arguments during an active popup is unverified.
  See [Microsoft's WebView2 profile guidance](https://learn.microsoft.com/en-us/microsoft-edge/webview2/concepts/user-data-folder)
  and [Google's trusted browser guidance](https://support.google.com/accounts/answer/2544838).

## Windows shutdown

At 15:46:06 the second candidate failed during process exit. Its dump
contains `0xc0000602` in CoreMessaging and DirectComposition on the
plugin's DLL detach stack. The Release link map matches the DLL's `.text`
section. Offset `0x26e97` is the return address from a COM release. The
static compositor pointer had been cleared while the dispatcher, graphics
context and WinRT helper were still live. This failure is separate from
the earlier null permission reply.

An isolated host using the same Flutter runner, real WebView2 plugin and
loopback test above reproduced exit code `0xc0000602` on `WM_CLOSE` after
the child had closed. The earlier harness used Dart process exit, which
did not exercise native window teardown. The Windows build uses a
build-directory copy of the locked 0.6.0 manager to schedule release of
the compositor and graphics context before shutting down the dispatcher
on the UI thread, after engine teardown and before COM uninitialization.
The Pub cache is unchanged. The hook needs review when upgrading the plugin.

The standalone test `windows/tests/webview_shutdown_test.cpp` checks that
pending dispatcher work drains and repeated shutdown is safe. With cleanup
omitted it returned 9. With the hook it returned 0 on ten consecutive runs.
The same loopback host then passed three consecutive real `WM_CLOSE` runs.
Each run confirmed the opener, permission denial, return to the parent and
child close before the host exited with code zero.

## Browser fallback and logout

Earlier candidates offered a manual browser handoff on Windows and Android
while there was a live authorization request. They reused the original request and
the existing PKCE listener. A browser handoff may return authorization before
the launcher Future completes. The Windows regression sends a duplicate
embedded callback after native delivery. It expects one exchange, one
return home and no personalized request until the matching embedded session
has been verified.

An explicit logout during failed profile creation previously allowed the
next successful preparation to publish the old profile without deleting
cookies. Regressions first reproduced zero deletions and premature profile
visibility. The manager now withholds the environment and cookie manager
until the requested deletion succeeds. The pending flag belongs to the
running process. Termination during a failed deletion is still unverified.

## Third Windows candidate

The local `0.7.4-win-login.3` x64 build uses diagnostic revision
`67bffb5-win031-r3-09b3b991257a` and the locked DAKit dependencies.
ZIP SHA-256 `7a6bd2e51ab1567401160f1270d14eb8cfb4e638041bc87975e999dae9d3534b`.
Executable SHA-256 `f19f9916b692c9dacc2b7cea5a81928374881e609fad22cff54f684a1c8a38d6`.
All 24 extracted files matched. The original runner and app entry point
were restored after the loopback test. The installed protocol handler
resolved to the extracted executable. With the system proxy enabled, one
controller loaded the official page at 16:03:21. The Google warning and
browser action were present. There was no synthetic injection in this run.

On 2026-12-19 a full run concurrent with a native build and the new logout
test failed four cases. One caught the early profile publication above.
Three mixed I/O and widget checks did not settle during the build. After
the profile fix, all six cases in the focused rerun passed. On the frozen
source, Dart format checked 253 files, Flutter analyze reported no issues,
44 focused checks and all 676 Flutter tests passed with version 0.7.4.
The four native activation cases also passed. No test timeout was extended.

The user chose browser authorization. Chrome opened the official page and
displayed the Google account button. The user reported returning to the
sign-in form after selecting it. The original process recorded no native
redirect or accepted callback between 16:03:18 and cancellation at 16:08:18.
No token exchange, web identity confirmation, saved snapshot or personalized
feed was recorded. The result does not identify an HTTP response code or
test delivery of a successful provider redirect. Google sign-in remains open.
The subsequent hint revision directs users to the original sign-up method
as described in [DeviantArt support](https://www.deviantartsupport.com/kb/en/article/what-should-i-do-if-i-am-having-trouble-logging-in).
The updated localized strings passed the 677-test suite.

The matching x64 repackage `0.7.4-win-login.4`, revision
`67bffb5-win031-r4-8cc1cb069628`, has ZIP SHA-256
`016405bf2c9e77044d2c0b3bb7fc5efb729b43688ff2f2e2c5bd789c2a3d715b`.
All 24 extracted files matched the build, including the new sign-up guidance
in the AOT payload. The executable, app_links and WebView plugin code
sections matched the third candidate. The fourth build was not used for
account sign-in. Locked packages are dakit_api 1.2.0, dakit_core 2.0.0,
dakit_flutter 1.1.0 and dakit_web 0.3.1.

## Windows callback integration

On 2026-12-19 a temporary Flutter Release test host used the same Windows
runner and activation code with protocol registration disabled to leave
the installed handler untouched. It used the actual app_links listener,
WebViewOAuthBridge and DAKit OAuth client. The browser, token endpoint and
stores were in-memory substitutes. A second process invoked the same
executable with a synthetic redirect for each case. The initial stale state
left the original request pending. A matching redirect completed it, followed
by an embedded duplicate and a native duplicate. The sender processes exited
with code 0 in 399, 187 and 81 ms respectively. The receiver counted one
exchange with a nonempty verifier, one token write and one home request.
The pending record was cleared. This checks delivery through the installed
plugin and transaction ownership without signing in to DeviantArt.

## Opening the page

The report switches only the Windows system proxy. With the HTTP/Mixed
endpoint enabled the login controller never reaches Dart. The runtime had
already created an environment with an explicit proxy argument. The visible
WebView omitted its ID, causing flutter_inappwebview_windows 0.6.0 to create
a second environment with default options in the same data directory.

An isolated Win32 probe used WebView2 SDK 1.0.2792.45 and runtime 159.0.4402.55.
Create a hidden controller, then call `CreateCoreWebView2CompositionControllerWithOptions`
in the same profile. Use a fresh temporary data directory for each row.
Both environment creations succeeded where two were requested.

| First environment | Second controller | HRESULT |
| --- | --- | --- |
| `--proxy-server=http://127.0.0.1:7890` | new default environment | `0x8007139F` |
| Default | new default environment | `S_OK` |
| Registered `dakit`, no override | new default environment | `0x8007139F` |
| Explicit proxy, registered scheme, or both | reuse the first environment | `S_OK` in all three runs |

The HRESULT belongs to the probe. The original report only has the plugin's
generic exception. Windows now owns system proxy routing. Explicit overrides
keep their browser argument. Visible login, hidden refresh and Cookie access
use the same configured environment. A missing ID cannot silently create
a default controller while startup is pending. An early logout waits for
the store before the next login.

## Returning to the original window

The same native runtime followed a loopback link with a user gesture to an
HTTP 302 targeting a synthetic `dakit://oauth/callback`. A CDP Fetch filter
at the Document request stage, as used by plugin 0.6.0, saw HTTP only.
Top-level `NavigationStarting` saw the redirect every time.

Registering `dakit` with an authority component, no secure-context flag and
no additional origins delivered `WebResourceRequested` locally. Completing
its deferral without a response kept the HTTP source and empty back history.
An empty 200 response committed the callback URI to history. The test host
had no OS handler for `dakit`, so the original external prompt was not reproduced.
See Microsoft's [scheme registration contract](https://learn.microsoft.com/en-us/microsoft-edge/webview2/reference/win32/icorewebview2customschemeregistration).

The Windows login page disables the plugin's Fetch-based override so
`onLoadStart` comes from top-level `NavigationStarting`. Only the current
controller and current transaction can claim the redirect. The expected
status 9 abort for an unserved scheme carries the previous HTTP URL.
The regression reproduced a spurious retry banner for a late callback.
Only the pending redirect's abort is consumed, with the guard reset on the
next ordinary navigation. Other errors follow normal handling.

The external fallback uses app_links 7.2.2's bounded `SendAppLink` for the
same runner class and executable. The original window handles foreground
activation asynchronously. On the original DLL, a slow window-position
handler held the sender after acknowledgement. A rejected message returned
the same result as no window and would have started another Flutter engine.
The reporter's exact wait stack remains unknown.

To rerun the handoff probe, use a Visual Studio x64 developer prompt in a
temporary directory with the original release's `app_links_plugin.dll`,
`flutter_windows.dll` and their dependencies. Set `DAVIEWER_SOURCE` to the
checkout. This creates only a test executable and leaves protocol registration
untouched.

```bat
cl /nologo /std:c++17 /W4 /WX /DUNICODE /EHsc "%DAVIEWER_SOURCE%\windows\tests\app_activation_test.cpp" user32.lib /Fe:activation.exe
activation.exe
```

All four cases passed. No receiver selects normal startup. A receiver that
waits for the sender to exit during activation gets one message and one
activation. Rejection and a withheld reply both select delivery failure
without starting a second engine. The receiver simulates a runner window,
so the probe establishes transport behavior only.

## Verification boundary

- Windows widget tests cover delayed preparation, failure and Refresh, logout
  during preparation, top-level-only delivery, stale and duplicate callbacks,
  and native-only delivery. The synthetic OAuth endpoint and Web Session
  fixtures exercise one exchange, one home load, persisted cookies and one
  personalized feed request. No production credentials were used.
- On a candidate, test a cold launch with the system proxy enabled, then
  direct/TUN. Confirm the official login form renders and accepts input.
  Complete a real authorization in the original window. Check one accepted
  callback, one successful exchange, matching account and Web identity,
  saved cookies, one personalized feed and retained identity on restart.
  If Windows offers to open DA Viewer, verify native forwarding with a
  current transaction in the same window.
- A synthetic mismatched state may confirm transport only. It must never
  exchange a code or navigate home. Do not capture callback URLs, authorization
  codes, state, tokens or Cookie values in diagnostic exports.
