# REG-033: Home first-page recovery after credential rotation

**Evidence:** In a 2026-12-31 Android report on v0.7.10, the Google callback,
token exchange, account lookup and same-account WebView verification completed.
The initial recommendation transport returned 24 items. The app discarded them
because the live cookies changed without confirmation. The first page loaded
after returning to Home; nothing retried immediately after the discard. The
report does not establish which cookie changed or why. See [REG-030](030-android-social-login-web-session-handoff.md)
for the separate OAuth and Google/Facebook issue.

**Contract:** Never publish the discarded page. If the still-owned first-page
request sees an unverified cookie change, ask the existing web-session verifier
to confirm the live cookie header. Fetch a replacement only for the same
account and session, and only under the verified header with current CSRF.
Allow at most one extra transport in total, sharing the existing retry budget.
Another credential change, logout, superseding request, or disposal cannot
publish either response. Pagination behavior does not change.

**Regression:** The app test swaps cookies during the first successful
transport, then serves a distinct item to the verified retry. It requires the
second page to reach the store without a gesture and the first never to enter
the store. Tests also attempt a second rotation and rotate during verification;
neither may publish data. On v0.7.10's source the first-page regression saw one
request instead of two. The patched source passed 73 targeted tests on Flutter
3.47.1. No live response payload or credentials are committed.

**Device acceptance:** Starting from v0.7.10's failing path, sign in with
Google and remain on Home. A rotation may discard the first response, but
recommendations should appear without returning to the tab or pulling down.
Google sign-in was observed on the original v0.7.10 run; Facebook and the patched
Android build have not been re-tested. This is not closure evidence for #156.

## Release verification

**Release Verified.** [v0.7.11](https://github.com/redtidev1918/DAViewer/releases/tag/v0.7.11)
was published as a stable release from source `e269a5c65b9db2f142417fcbe2ac6266c6bdb3c5`.
[Release run 52930028298](https://github.com/redtidev1918/DAViewer/actions/runs/52930028298)
built Android, Windows, and the unsigned macOS preview. All three public downloads
matched both SHA256SUMS and RELEASE-METADATA.json. The [Chinese download page](https://redtidev1918.github.io/DAViewer/download)
and [English download page](https://redtidev1918.github.io/DAViewer/en/download) each linked all three v0.7.11 packages.

The fix in [PR #197](https://github.com/redtidev1918/DAViewer/pull/197) passed formatting, analysis,
721 local app tests, CI, and the SDK candidate checks. SDK dependencies remained
`dakit_api 1.2.1`, `dakit_core 2.0.0`, `dakit_web 0.3.1`, and `dakit_flutter 1.1.0`.
**Android Verified** and **Original Incident Verified** remain pending for this patch.
