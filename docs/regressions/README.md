# DAViewer Regression Catalog

Status meanings: `Verified` means an automated test or direct local evidence
closed the contract; `Partial` means code/tests cover part of it; `Unverified`
means only static inspection exists; `Blocked by Environment` means the local
machine cannot produce the required evidence.

| Id   | Contract                                        | Status         | Evidence |
|------|-------------------------------------------------|----------------|----------|
| R1   | collections/all rebuild storm                   | Partial        | Historical unconditional `NotificationListener` path documented in `002`; new `session_decoupling_test.dart` proves Web Session transitions do not refetch favourites. Original 0.6s runtime trace not re-captured locally. |
| R2   | Web anonymous → no API refresh                  | Verified       | Integration tests cover Web Session change → no `collections/all`, watched feed, or `messages/feed` request. |
| R3   | API refresh → no WebView reload                 | Partial        | `web_login_lifecycle_test.dart` proves API session error/rebuild/challenge does not recreate controller or call reload. Actual token-refresh event still only static-audited. |
| R4   | challenge → no auto reload                      | Verified       | `web_login_lifecycle_test.dart` triggers challenge banner + rebuild; controller create stays 1, reload stays 0. |
| R5   | notice dismiss                                  | Verified       | `test/app_notice_host_test.dart`: dismiss hides, healthy period allows re-show. |
| R6   | notice geometry                                 | Verified       | Widget test pins AppBar/content geometry and bottom navigation clearance. WebView runtime geometry not yet observed. |
| R7   | no duplicate auth notice                        | Partial        | Home inline Web Session LoginPrompt removed; duplicate-count widget test not yet added. |
| R8   | programmatic scroll no pagination               | Verified       | `artwork_feed_grid_test.dart`: rebuild and `jumpTo` produce no loadMore. |
| R9   | real scroll pagination                          | Verified       | Trackpad `PointerScrollEvent` and drag widget tests both page. |
| R9b  | trackpad/wheel pagination                       | Verified       | `PointerScrollEvent` widget test pages at the bottom; drag path still works. |
| R10  | duplicate pagination dedup                      | Verified       | `artwork_feed_controller_test.dart`: overlapping `loadMore` shares one request. |
| R11  | bounded failure retry                           | Verified       | Backoff blocks repeat HTTP and resets after success. |
| R12  | mature_content contract                         | Verified       | `official_repositories_test.dart` locks `seed + mature_content=true`. |
| R13  | dispose stops request                           | Verified       | `artwork_feed_controller_test.dart`: post-dispose loadMore makes no request. |
| R14  | page completion re-arms load-more (controller state) | Verified   | `artwork_feed_grid_test.dart`: `page completing at the bottom loads again even if content barely grows` (re-arm on paginating → idle; next bottom drag pages even with no scroll-extent growth). |
| R15  | pull-to-refresh from any scroll position        | Verified       | `artwork_feed_grid_test.dart`: `pull-to-refresh from a scrolled position works in one gesture` (single pull-down from mid-scroll triggers onRefresh). See `007`. |
| R16  | drag at the exact bottom still pages            | Verified       | `artwork_feed_grid_test.dart`: `a drag at the exact bottom asks for the next page` (bottom-edge overscroll triggers loadMore) and `page completing at the bottom loads again even if content barely grows`. See `006`. |
| R17  | startup tells proxy vs network; web-session verdict is authoritative | Partial | `home_refresh_no_probe_test.dart` and `app_strings_test.dart` cover localized startup copy and the no-probe rfy path. See `008`; a real-device no-proxy/proxy cold-start trace is still required. |
| R18  | rfy 200 is not web-session proof; anonymous verdict surfaces recovery | Verified | `test/web_session_status_test.dart` (real-browser arbitration: confirmed→healthy, anonymous→needsLogin, failure→unverified) and `test/home_refresh_no_probe_test.dart` (rfy success no longer marks healthy; anonymous verdict shows recovery UI and sends no rfy request). See `009`. |
| R19  | background probes never downgrade auth verdict; feed failures are not login prompts | Verified | test/home_pagination_no_auth_damage_test.dart (pagination 403 + unavailable probe keeps healthy identity; persistent 403 yields rfy.feed.unavailable, not web.session.unavailable), test/web_session_refresher_probe_test.dart (unresolved page → unavailable, never anonymous). See 010. |
| R20  | single verdict write path; background probes are pure observers | Verified | test/web_session_verdict_policy_test.dart (full evidence matrix incl. authoritative real-browser anonymous and unavailable→unverified) plus all 298 existing tests passing after routing every verdict mutation through WebSessionStatusController.applyVerification (generation-guarded). Refresher writes only CSRF (updateCsrf); AppNoticeHost no longer starts session checks. See 011. |
| R21  | literature deviations render text instead of blank detail/broken previews | Verified | test/literature_deviation_test.dart covers the text card, body fetch for a /art/ literature deviation, and no body request for image works. flutter analyze is clean; the full suite (312 tests) passes. See 012. |
| R22 | mature related previews preserve restriction reasons and use canonical media; expired web sessions expose recovery | Partial | `artwork_access_state_test.dart`, `artwork_media_hydration_test.dart`, `web_session_status_test.dart`, and `artwork_detail_navigation_test.dart` cover combined restrictions, unknown causes, source boundaries, stale results, web fallback, card updates, verification, and recovery. The full suite passes 337 tests; the reported live artwork still needs account/device confirmation. See [013](013-mature-related-preview.md). |
| R23 | one trigger layer decides when to verify the web session; no page judges it alone | Partial | `web_session_coordinator_test.dart` covers the three response signals, the exclusions, periodic and resume triggers, `shouldVerify` gating, pause/dispose, trigger isolation, and provider attach/detach on the shared Dio. Real-device timing of the periodic check, WAF suppression, and background timer freezing are still unobserved. See [014](014-web-session-trigger-coverage.md). |
| R24 | headless WebView waits for the post-challenge navigation before judging identity | Verified | `web_session_refresher_probe_test.dart` (unresolved first stop → no verdict; second navigation confirms; stop limit yields unavailable, never anonymous) and `home_refresh_no_probe_test.dart`. Full suite passes 410 tests. See [018](018-headless-webview-second-navigation.md). |
| R25 | a first page has one owner: recovery and an explicit retry are one transaction, a user gesture always refetches | Verified | `home_refresh_no_probe_test.dart` (explicit retry → 1 rfy request; pull-to-refresh → exactly one more), `home_pagination_no_auth_damage_test.dart`, and `artwork_feed_controller_test.dart` `first-page ownership (session context)`: same-context repeat refresh is a no-op, rotated CSRF/Cookie refetches, `forceRefresh()` always fetches, failure releases ownership. See [019](019-first-page-request-ownership.md). |
| R26 | recommendation cache is a preview, never a prerequisite, and never leaves a pending timer | Verified | `home_refresh_no_probe_test.dart` mounts `PersonalizedFeed` with no cache directory and still gets one live request plus real items with no residual timer; cache-backed widget tests inject a temp directory; hydration never marks the first page as fetched, so a cold start always requests live data. See [020](020-personalized-feed-cache.md). |
| R27 | Android third-party sign-in, OAuth→Web Session handoff, and first personalized-feed request | Partial | The host suite reproduces duplicate home navigation and stale callback selection on the baseline. Real-device rendering and first-visit session recovery are tracked in [REG-030](030-android-social-login-web-session-handoff.md). |
| R28 | Windows WebView2 proxy startup and OAuth return to the original window | Partial | [REG-031](031-windows-login.md) records native probes and widget tests. The [v0.7.5 reporter retest](031-windows-login.md#reporter-retest) verified issues #164 and #165 on the original Windows machine; the external Open DA Viewer prompt and Google return were not verified by that retest. |
| R29 | Windows video playback and recovery after initialization fails | Partial | [REG-032](032-windows-video-playback.md) covers the widget regression and Windows candidate playback. |
| R30 | First page retries after a verified cookie rotation | Partial | [REG-033](033-home-first-page-credential-rotation.md); patched Android run pending. |

## Evidence still required before calling the architecture closed

REG-030: [Android third-party sign-in and Web Session handoff](030-android-social-login-web-session-handoff.md) records the host reproduction and repair. Device evidence is still required for return-page rendering, the first personalized feed, retained-session restart and the original Issue #156 transport failure.

REG-023: [cached preview pagination lock](023-cached-feed-pagination-lock.md)
has a failing reproduction on the exact v0.5.16 commit and passing host
Widget/Provider regressions after repair. Physical Android pagination acceptance
remains PENDING; do not confuse this with on-device incident closure.

REG-024: [runtime session misjudge and pagination-time login UI](024-runtime-session-misjudge.md)
closes the code-level causes of the two 2026-10-13 user reports (group-2 weak
evidence warning; single-anonymous-sample logout with high-frequency media/403
trigger surface). Code Verified locally (522 tests); the on-device trigger
sample was never captured, so Original Incident Verified stays PENDING and the
new diagnostic fields (triggerSource, decisionReason, probe sample events) are
the evidence path for any recurrence.

2026-10-12: v0.5.13 failed the original Android cold-start incident despite its
automated checks. REG-018/019 describe earlier coverage, not closure of that
incident. See [REG-021](021-android-session-recovery.md) for the shared observer,
recovery transaction, RFY adoption policy and cross-launch log export; device
acceptance remains PENDING.

Headless probe and cache: see [REG-018](018-headless-webview-second-navigation.md),
[REG-019](019-first-page-request-ownership.md), [REG-020](020-personalized-feed-cache.md).
Automated coverage includes the challenge-page stop sequence, request ownership
(recovery vs retry vs pull-to-refresh), and cache-off cold start. Device evidence
still required: a real logged-in cold start showing exactly one `rfy/deviations`
first-page request, the challenge→navigation timeline in the headless probe log,
and the cache preview appearing before the first live response.

Update detection and notes: see [REG-015](015-update-notes-and-detection.md).
Automated coverage includes release build arguments, API fallback, restart,
concurrent checks, failure preservation and persisted dismissal. Real installer
version display and lifecycle timing still need device verification.

Personalized recommendation gating: see [REG-016](016-personalized-session-gate.md).
Constructed anonymous and challenge responses block requests before generic
HTTP 200 content can be accepted. The reported live session remains unverified.

Recommendation degradation and recovery: [REG-017](017-recommendation-capability.md)
records the historical group-2 rejection behavior and its tests. [REG-022](022-degraded-rfy-empty-home.md)
established that healthy sessions also receive group 2. [REG-024](024-runtime-session-misjudge.md)
removed that cursor signal as an independent trigger for a warning or forced
session check. Group 2 alone does not establish the session state.

- Mac run: record actual collections/all request count and caller around the
  favourites/home flows.
- Mac run: capture webview login screen/controller/load challenge counts;
  controller created and load start must remain stable across rebuilds and
  challenge state changes.
- Mac run: physically scroll the personalized feed through at least two pages
  and pull-to-refresh once.
- Real run: rfy success log shows blurred=N on a page containing a known
  paid/locked work, distinguishing "no locked works in this page" from "parser
  misses the signal" (see REG-006).
- Mac run: notice anonymous → dismiss → healthy → anonymous flow, plus visual
  check that the banner never covers the last row, nav bar, or refresh gesture.

## Keychain acceptance

Project does not purchase Apple Developer Program. Stable signing and
notarization are intentionally out of scope, so Debug
ad-hoc / TeamIdentifier=none and a locally unsigned Release are accepted
environment limits rather than release blockers. Application-side behavior
(independent DAViewer Account service, no legacy ad-hoc reads, no startup
delete/create loop) remains the Keychain acceptance contract.
