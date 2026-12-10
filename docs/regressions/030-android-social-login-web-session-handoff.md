# REG-030: Android third-party sign-in and Web Session handoff

**Date:** 2026-12-10  
**Platform:** Android  
**Status:** Observed on device; root cause not yet isolated; no code fix verified.  
**Related report:** [Issue #156](https://github.com/redtidev1918/DAViewer/issues/156)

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
   - The current `_handlePossibleOAuthCallback` is called from multiple navigation hooks and invokes both `bridge.addCallback(uri)` and `loadUrl('/')` whenever it sees the callback. Audit this for duplicate delivery: `WebViewOAuthBridge.addCallback` currently forwards each accepted URI and does not itself deduplicate it, despite the caller comment describing the operation as idempotent.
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

## Current disposition

Keep [Issue #156](https://github.com/redtidev1918/DAViewer/issues/156) open. This record is an evidence and investigation baseline only. No implementation fix, regression test, release, or device acceptance is claimed by this document.
