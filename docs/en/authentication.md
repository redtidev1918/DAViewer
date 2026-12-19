---
title: Authentication and session recovery
description: Implementation contracts for authentication and session recovery in DAViewer — session roles, cold start, the recovery transaction, and cookie import rules (everyday steps live in the Help Center).
---

# Authentication and session recovery

**Language / 语言:** [中文](/authentication.md) · English

DAViewer identifies the user through the official DeviantArt OAuth session.
DeviantArt and the selected provider handle credentials and security checks on
their own pages. DAViewer never receives or stores passwords in either flow.

## User guide

Everyday sign-in steps, CAPTCHAs, what to do when the session expires, cookie backup/import, mature-content settings, and app updates live in the Help Center: [Login and account](help/login-and-account.md) and [FAQ](help/faq.md); proxy setup steps are in [Networking and proxy](help/network.md). See [Networking internals](networking.md) for WebView coverage.

The sections below describe implementation and recovery rules for maintainers.

## Android recovery transaction

The original v0.5.13 Android incident still has no device acceptance: why `rfy-4` was discarded needs candidate-build logs and cannot be determined from existing ones.

`WebSessionStatusController` coordinates recovery single-flight across cold start, response signals, foreground resume, and feed refreshes; an account-epoch change invalidates older results, and no cookie, OAuth token, or CSRF value alone grants health. WebView observation is conservative: only an explicit `anonymous` page is sign-out evidence — the first sample never concludes, and sign-out completes only if a corroboration pass stays anonymous, while `confirmed` samples complete immediately so real sign-outs are never delayed. Recommendation requests are owned by `ArtworkFeedController`; a credential rotation the verdict chain has not confirmed is conservatively discarded as `credentials_changed`. Full transaction rules, observer verdict policy, and guards: [REG-021](../regressions/021-android-session-recovery.md) and the `docs/agent-tasks/session-recovery/` archive. The newer Android third-party sign-in white-screen and OAuth/Web Session handoff evidence is tracked in [REG-030](../regressions/030-android-social-login-web-session-handoff.md).

Diagnostics exports the latest 20 launch files, up to 512 KiB per launch, with redaction and visible truncation markers. The 120-line display is only a preview. Each launch writes its own file, and serialized flushing limits loss, though an abrupt kill can still lose the final write. Logs carry buildRevision; a candidate APK's signature and that SHA must be checked before in-place upgrade.

Existing status names remain compatible: healthy=verified, unverified/unavailable=inconclusive, anonymous=explicit signed-out evidence, locked=blocked. Recovery and interaction are transaction phases.

## One-entry sign-in contract

Signed-out users on Windows and Android see **Use browser** as the primary
action and **Sign in within the app** as the alternative. DAKit starts the
OAuth/PKCE transaction and its five-minute callback timer only after the user
chooses a method. macOS opens the embedded sign-in page directly.

- **Use browser** calls DAKit's `SystemUriLauncher`, which uses `url_launcher`
  to open only the current DeviantArt authorization URL in the system browser.
  Popup and intermediate page URLs stay private to their WebView. The login
  screen retains ownership as `app_links` delivers `dakit://oauth/callback`
  to the app. When the user stays with this method, DAViewer creates the
  sign-in WebView only after DAKit exchanges the code. It then loads the
  DeviantArt home page to verify the web session.
- **Sign in within the app** loads the authorization URL in the sign-in WebView.
  An accepted success callback triggers one home navigation and starts a fresh
  bounded observation period.

Native and embedded callbacks must match the active `state`. Only one can claim
the transaction. Embedded delivery also requires the owning WebView. A native
cold-start callback must match the persisted pending transaction. DAKit checks
PKCE and exchanges the code. Android disables `flutter_deeplinking_enabled` so
Flutter routing cannot consume the same callback as `app_links` and remove the
login screen early.

Windows registers `dakit` in the shared WebView2 environment and receives
top-level redirects through `NavigationStarting` via `onLoadStart`. A 302 can
skip the plugin's Fetch interception. The callback has no document response,
keeping the authorization code out of navigation history. System browser
authorization uses the Windows protocol handler and `app_links`. After
acknowledgement the original window restores itself asynchronously.
`native redirect observed` records delivery to Dart. Only `callback received`
records acceptance by the active transaction.

On Windows, user-initiated authorization popups on the official site attach
by native window ID, keeping the opener alive. The login page, popup and
background probe explicitly deny device permissions to avoid a null plugin
reply. The ZIP distribution uses WebView2's default data directory. Moving
to another directory does not inherit the previous folder's browser profile
or the user's regular browser session. Verify Google identity, DeviantArt
authorization and the web session separately. See [REG-031](../regressions/031-windows-login.md).

Switching methods while authorization is pending keeps the original URL,
PKCE transaction and deadline. Refresh after expiry starts a new transaction
without replaying the expired request. The system browser has its own cookies.
If prompted to **Verify session**, users can verify the same account in the app
without starting another OAuth transaction.

Account loading prompts a fresh sample of the current document. The login page
closes automatically after a matching Web identity, CSRF and saved Cookie
snapshot are available. Sync status appears above the WebView. If observation
expires, the page shows an unverified-Web-session message and retains OAuth and
cookies. Refresh starts another bounded window. A late sample from an expired
window cannot close the page or trigger the feed.

DAKit owns token/PKCE storage and protocol parsing. Token writes, generation checks
and obsolete cleanup share one serialized transaction. Timeouts do not release
unfinished native I/O or erase valid same-generation late writes. App logout starts
SDK fencing before host I/O and never retries old cleanup against a new account.
RFY uses the public SDK fetcher with the owner's `CancelToken` and
`retryInvalidCsrf: false`, replacing the app's duplicate Dio/DTO implementation.

DeviantArt provides sign-in, registration, password recovery and the available
providers. Accounts created with Google should continue using Google. Sign-in
may still return 403. Embedded sign-in retains the Android WebView User-Agent
on Android and uses a desktop User-Agent on desktop platforms. DAViewer never
simulates provider clicks or copies system browser cookies. Users complete
account selection and human verification on the provider's page.

## Session roles

- **OAuth session** (secure storage) powers the official API: daily
  deviations, artwork lookup, favourites, watch, and downloads, plus the user
  list in search results.
- **Web session** (the WebView's cookies plus the CSRF token and login state,
  persisted locally and restored at startup) powers the website-only adapters:
  the personalized `rfy/deviations` feed, collection contents, and the artwork
  list in search results (website endpoint `_puppy/dabrowse/search/deviations`
  first, official `browse/home?q=` as fallback). The signed-in
  cookies are snapshotted into the app's own storage and re-injected on a cold
  start when the platform WebView store lost them (e.g. across an app update),
  so the personalized feed survives without another sign-in.

The web-session cookies, CSRF token and account name use platform secure storage,
separately from OAuth tokens. On upgrade, the old `web_session.json` is migrated:
write the secured copy and verify it by reading it back before deleting the old
file. Storage errors preserve existing credentials for retry; the app never
falls back to writing plaintext. Until migration succeeds, treat the old file
as a sign-in credential and do not copy or publish it.

Web identity may arrive before the OAuth account; account arrival resamples the
current document without requiring another navigation. CSRF and cookies alone
never prove a healthy session, and old account generations cannot replace it.

Cookie snapshots preserve each cookie's domain, path, expiry, Secure, and
HttpOnly metadata. Same-name cookies on different domains remain separate and
are restored with their original metadata. Legacy `name→value` snapshots migrate
on read. Concurrent session checks share one in-flight verification; generation
checks discard late results from earlier attempts.

The login screen **dismisses itself only when OAuth is (or has just become)
signed in and the server confirms the web session**. A first-time login never
closes on the web Cookie alone; the screen waits for the OAuth transaction.
When only the web session was lost and OAuth is already signed in, it still
closes automatically without asking for a second approval.

While waiting, the user can cancel and reopen. Cancelling or starting a new
attempt clears the pending transaction so a stale callback cannot absorb a later
login. Settings, proxy, diagnostics, updates, About, language, and appearance
remain reachable before sign-in.

The in-memory PKCE transaction is authoritative while the app process remains
alive. Its secure-storage copy exists only to recover a callback after a process
restart: failure to write, read, or clear that recovery copy must never overturn
the live authorization result. Sign-in is reported as successful only after the new token is stored securely.

## Cold-start contract

1. With no cold-start OAuth callback, skip pending-transaction storage and read
   only the current OAuth token.
2. Treat only missing or revoked credentials as signed out. Temporary network,
   upstream, timeout, parsing, and Keychain-availability failures preserve an
   established session.
3. Record non-sensitive session evidence only after secure storage has
   successfully read or written tokens. This prevents a first-run network error
   from routing an anonymous user into Home while preserving offline recovery
   for existing users.
4. Explicit logout clears the current OAuth store, session evidence, and the
   WebView cookies.

`oauthSessionKnown=false` is authoritative after an explicit logout: a leftover
secure-storage token must not revive the signed-in UI on the next cold start.
Web-session usability is also confirmed by the DeviantArt home page
(`@@publicSession.isLoggedIn` + `@@publicSession.user.username`); a local Cookie alone is not proof. However,
neither a bare HTTP home probe (WAF-distorted) nor a successful
`rfy/deviations` request is health evidence: an anonymous Cookie also gets an
HTTP 200 answer with generic content. A bare anonymous verdict is arbitrated by
the real headless WebView (the same Cookie stack as login): same account →
healthy; the real browser confirmed anonymous **after one corroborating
reload** → anonymous and a re-login prompt; real-browser probe failure → stays
unverified, never a silent downgrade. Empty local cookies and transient
cookie-store read failures under a claimed signed-in account likewise produce
unavailable, never anonymous.

The headless probe uses the shared observer's bounded window rather than a
three-load-stop counter. Challenge, missing and initializing identity remain
inconclusive. Expiry without trusted identity returns unavailable (unverified),
never anonymous.

The personalized feed's first page has one owner (see
[REG-019](../regressions/019-first-page-request-ownership.md)): verification
recovery and an explicit retry are one transaction and issue one request;
`refresh()` is idempotent while the loaded page still belongs to the live
session context (CSRF + Cookie fingerprint), and a rotated context refetches.
User gestures (pull-to-refresh, reload) use `forceRefresh()` and always refetch.
Login confirmation **no longer** invalidates the feed provider — recovery is
owned by the healthy-transition listener and the session-identity select. The
recommendation cache is a cold-start preview only (see
[REG-020](../regressions/020-personalized-feed-cache.md)): per-account, versioned,
atomically written, and never allowed to block or break the live request.

Ownership boundary (see [REG-011](../regressions/011-session-boundary-refactor.md)): only the verification layer may
produce a verdict; cookie storage, background probes (CSRF rotation only),
feed success/failure, and UI have no write access. Every verdict change goes
through the single `WebSessionStatusController.applyVerification` entry point
with generation protection and source logging; `webSessionReadyProvider` means
startup readiness only, never session health.

## Detecting an expired Cookie during use

After startup, session loss has exactly one trigger: `WebSessionCoordinator`. It watches web responses on the shared HTTP client — HTTP 401/403, a redirect that ends on `/users/login`, and a nested `mature_loggedout` entry in the payload — and re-checks once a minute plus immediately whenever the app returns to the foreground, so a dead Cookie that still yields HTTP 200 content is detected too. CDN/image hosts, the verifier's own home probe, and OAuth endpoints are not session evidence. The trigger layer only reports signals; it never decides. An explicit web-login restriction or unexplained blurred preview requests a web-session check even within the five-minute healthy cache. A known payment restriction alone does not request a Cookie check. Concurrent cards share one check; later triggers are throttled to 30 seconds and respect network/challenge backoff. Blur is a reason to verify, not evidence that the Cookie expired. See [web session and notices](../architecture/web-session-and-notices.md) for the topology and exclusions.

A confirmed anonymous session shows a sign-in action on both the main screen and artwork details. Network failures and challenge pages do not produce an expired-Cookie prompt. A confirmed login clears previous media-resolution markers and reloads detail, extra pages, original-file lookups, and related artwork.

Suspicious related previews are also checked against official OAuth detail data for the same artwork, with full web detail as a fallback. The author and artwork path must match, and the response must provide clear media or an explicit access gate before updating the cache. Genuine paid restrictions remain. Inconclusive checks preserve the server preview without editing its blurred URL. See [artwork access states](architecture/artwork-access.md) and [REG-013](../regressions/013-mature-related-preview.md).

## Authentication transaction lifecycle

Every login entry point (Home, Settings, Daily, Watched, Favourites,
Notifications) enters the same `AuthController` transaction:

1. When starting a new authorization, `AuthController.retryLogin` cancels any
   stale OAuth transaction before starting a new PKCE flow. Switching methods
   reuses the current unexpired transaction.
2. After the OAuth callback/token write, the global state converges to
   `signedIn` only once the account profile has loaded.
3. The web Cookie is server-verified against the DeviantArt home page; the
   login screen closes only when OAuth and the web session both satisfy the
   contract.
4. Logout, cancellation, and every new login increment an authentication epoch;
   stale in-flight account loads cannot set the state back to `signedIn`.
5. OAuth-backed providers (Daily, Watched, Favourites, Notifications) all watch
   the `AuthController` identity; a fresh `signedIn` automatically invalidates
   and refetches them without page-local refresh hacks.

State semantics:

- `signedOut`: OAuth is missing, definitively revoked, or the user logged out;
- `signedIn`: OAuth token and account profile have converged and the API is usable;
- `anonymous`: DeviantArt confirmed the web Cookie is anonymous/expired; this
  only degrades web recommendations and never kills a valid OAuth session;
- `unavailable`: WAF, unexpected HTTP response, or network failure; back off
  instead of treating it as signed out or prompting repeatedly;
- `signingIn / signingOut`: a login/logout transaction is in progress.

Token and recovery storage use the `DAViewer Account` Keychain service. Older
ad-hoc items are not queried, so legacy records do not block authorization. The
current macOS build script has no stable preview-certificate import or
notarization step; a system Keychain prompt may still appear after an update.

Local `ad-hoc / no TeamIdentifier` is an accepted environment limit. Missing
paid Developer ID signing does not block a release, but repeated app-side
Keychain read/write/delete/create cycles require investigation. See the
[Release gate](../release-gate.md) (Chinese).

The Home **推荐 / For you** tab is the website's personalized `rfy/deviations`
feed, fetched with the WebView's Cookie and CSRF token. It requires a signed-in
web session; when the web session is absent, still restoring, or authoritatively
anonymous, the tab shows the sign-in/recovery prompt and must **never silently
render the generic content an anonymous Cookie receives**, nor auto-switch to
the **每日精选 / Daily** tab (official OAuth API, web-session independent,
shown only on explicit user navigation). The product must not label these two
sources as equivalent.

Recommendations require a server-confirmed web identity from the last five
minutes. Confirmed anonymity prompts sign-in. A network failure or challenge
blocks loading and offers web sign-in without declaring the Cookie expired.

A signed-in identity does not guarantee that recommendations were
personalized. A historical cursor signal (`vespa_content_group=2`) correlated
with generic fallback content (REG-009/022), but the protocol meaning is
**unverified**: server-confirmed signed-in sessions receive it too. A
suspected-generic batch is therefore displayed normally, never persisted as
the personalized cold-start cache, and **never by itself** constitutes a login
problem or a user-visible degradation notice (REG-024 RC1; diagnostic logs
only). A genuinely dead session is still identified by the authoritative
verdict chain and shows the recovery entry point.

## Public website adapters

A few detail-page features require undocumented public website data, such as
numeric-id resolution and collection contents. The embedded WebView's web
session (cookies and CSRF token) provides this on demand. These public detail adapters do not require a separate sign-in. When unavailable,
they retry or use preview data or an official-API fallback according to their
capability policy. Personalized Home recommendations have the session
requirements described above.

Legacy browser cookies are accepted only for public adapter compatibility. If
they expose a username different from the OAuth account, they are cleared to
prevent mixed-account data.

## Cookie import contract

Steps for viewing, copying, and importing cookies in Settings → **Account cookies** are in the Help Center's [Login and account](help/login-and-account.md). This section keeps the implementation contract only: the dialog prefers the live WebView cookies, falling back to the persisted snapshot when the WebView store cannot be read. Cookies are login credentials; export is a manual, user-initiated copy, the app sends nothing anywhere, and diagnostics/report output never includes cookies.

Import accepts exported JSON, a browser-extension cookie array (non-DeviantArt domains are ignored), or a `name=value; …` Cookie header. It is the most identity-sensitive write in the app and follows a strict one-account rule (`evaluateCookieImportIdentity`):

1. The imported cookies must carry a signed-in `userinfo` username; an
   anonymous paste is rejected.
2. If an OAuth account is signed in, the imported username must match it.
3. If the live WebView already has a signed-in web session, the imported
   username must match it.
4. A conflict is rejected **before any cookie is written**. The app never
   overlays one account's session onto another. To switch accounts the user
   signs out first.
5. After injection the username is read back from the cookie store. If
   DeviantArt does not recognize the claimed session (expired/invalid
   cookies), the previous cookies are restored and nothing is persisted.

After verification, DAViewer saves the snapshot, updates the web-session state
and refreshes CSRF. A web-only import supports website adapters and the
personalized feed. Official API features still require OAuth/PKCE. Users can
dismiss the authorization prompt after import. To reuse imported cookies on
Windows and Android, select **Sign in within the app**. The system browser
uses its own cookies.

`mature_content: true` is only a request flag; DeviantArt account browsing preferences remain authoritative, and Settings links directly to them — the app does not bypass account restrictions (user-facing notes in the Help Center [FAQ](help/faq.md)).

## User-facing error policy

Raw endpoint names, parser errors, HTTP payloads, package identifiers, and
provider internals belong in Diagnostics. User UI states what failed and the
next useful action. Authentication errors offer retry, reopen, cancel, proxy,
and settings paths without claiming that a provider challenge is an App network
failure. Secure-storage errors are never displayed as the raw phrase “Unable to
access”; token-storage failures are distinguished from recovery-record cleanup
warnings so the user is not told that a completed authorization was a network or
account failure.
