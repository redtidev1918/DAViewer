# REG-032 · Windows video playback and initialization errors

This record covers the Windows video backend in v0.7.5–v0.7.6. Starting in
v0.7.8, DAViewer uses the system WebView for desktop artwork video playback.
The module checks below apply only to the historical candidate and release.

**Evidence — Partial.** [Issue #169](https://github.com/redtidev1918/DAViewer/issues/169)
reports that opening a video artwork in the v0.7.5 Windows ZIP leaves
the detail view on a loading spinner indefinitely. The Windows plugin
list has no video backend.
The locked `video_player 2.14.1` waits for platform player creation to
complete before disposal can finish. When platform creation throws, the
detail view can wait indefinitely while trying to display the error.

The Windows Dart video platform is provided by `fvp 0.40.0`. Its Windows
plugin declares `VideoPlayerRegistrant`. Existing Android and macOS
video_player backends still handle playback on their platforms. This change
does not affect how the hosted DAKit packages resolve video URLs.
The Windows packaging script checks that the resulting ZIP contains
both `fvp.dll` and `mdk.dll`. The plugin CMake target is named `fvp_plugin`
and sets its Windows output name to `fvp`.

The widget test makes player creation throw once, checks that the spinner
is replaced by the error and retry button, and then verifies playback starts
on retry. On the older code it failed because the spinner remained visible.

For the Windows candidate, the original reported artwork URL was unavailable,
so this is a substitute-artwork acceptance and the original reported artwork
could not be retested. We used the public SFW
[SendMeOnMyWay Map Part 2 video](https://www.deviantart.com/saberstudio/art/SendMeOnMyWay-Map-Part-2-1038862813)
(white tiger running animation).

### Joint CI

- Run [51229519994](https://github.com/redtidev1918/DAViewer/actions/runs/51229519994)
  for PR [#170](https://github.com/redtidev1918/DAViewer/pull/170) at commit
  `915d88134a7a663a9c263220e28f1c0c5f004c99` passed all 4 jobs:
  - `quality` (3m38s)
  - `candidate (ubuntu-latest)` (7m28s)
  - `candidate (windows-2022)` (7m1s)
  - `candidate (macos-26)` (7m15s)

### Windows candidate playback verification (2026-12-23)

- Package: `DAViewer-0.7.5-win-video.169-915d881-x64.zip`
- SHA-256: `da11f6cd9b10d87c0b3852bec5583a9b64b2caea9ebf4947384ceb47e7edb24e`
- Built-in revision verified from startup log:
  `buildRevision=915d88134a7a663a9c263220e28f1c0c5f004c99`
- Loaded video modules in the running process: `fvp.dll`, `mdk.dll`
  (MDK `0.41.0`, git `563feb8`), `d3d11.dll`, `dxgi.dll`, `OPENGL32.dll`, and
  `ffmpeg-9.dll` (loaded dynamically after opening the video artwork).
- Method: launched the extracted `daviewer.exe` in a non-activating invisible
  background window (`LWA_ALPHA=0`, foreground window unchanged), opened the
  substitute URL via the in-app Open link dialog (`PostMessageW`), and captured
  6 sequential `PrintWindow(PW_RENDERFULLCONTENT)` frames of the `FLUTTERVIEW`
  client area (`1264 x 681`) at ~2.0–2.5s intervals.
- Observed results:
  - Detail route opened `/artwork/1038862813`; metadata returned HTTP `200`
    (`deviation/download/...` returned HTTP `400`, which did not block video
    playback).
  - Visual inspection confirmed 6 distinct running-animation frames (not a
    static cover, spinner, or black frame).
  - Consecutive pixel-diff across the media viewport (`x: 15%..85%, y: 10%..60%`):
    - `t0 -> t1` (`dt=2.07s`): `changed_frac=0.519`, `mean_abs_diff=41.34`
    - `t1 -> t2` (`dt=2.06s`): `changed_frac=0.9323`, `mean_abs_diff=115.06`
    - `t2 -> t3` (`dt=2.06s`): `changed_frac=0.7279`, `mean_abs_diff=60.79`
    - `t3 -> t4` (`dt=2.51s`): `changed_frac=0.6988`, `mean_abs_diff=54.71`
    - `t4 -> t5` (`dt=2.06s`): `changed_frac=0.5071`, `mean_abs_diff=42.81`
  - Controls overlay after tapping the player area showed active playback
    (pause button visible) and advancing timeline:
    - `t4`: `0:02 / 0:08`
    - `t5` (+2.06s): `0:04 / 0:08`
  - Windows Application Event Log recorded no crash events for `daviewer`,
    `fvp`, `mdk`, or `ffmpeg`, and the process exited cleanly on `WM_CLOSE`.
- Evidence boundary:
  - Original reported artwork could not be retested (no URL provided).
  - Audio output was not captured in this background verification run.
  - Web session was classified anonymous during this run (`secure=5` cookies),
    while OAuth API login remained active and public video playback succeeded.
  - Status remains `Partial` until the original reported artwork is retested.

### Release 0.7.6 {#release-0-7-6}

- **Release Verified** (2026-12-23).
- PR [#170](https://github.com/redtidev1918/DAViewer/pull/170) merged to `main`
  as `104270781b96ddb872aaaa6017d0ecb3f0830889` (with bilingual
  `.github/release-notes/0.7.6.md` merged notes-first).
- Version PR [#171](https://github.com/redtidev1918/DAViewer/pull/171)
  (`chore(main): release 0.7.6`, `0.7.6+245`) passed all checks including
  three-platform dry-run builds and merged as
  `638e4a75e285f7076fb0146af830c60546fa03cf`.
- DAKit published dependencies retained without overrides:
  `dakit_api 1.2.1`, `dakit_core 2.0.0`, `dakit_web 0.3.1`,
  `dakit_flutter 1.1.0`.
- Release workflow run
  [51242721844](https://github.com/redtidev1918/DAViewer/actions/runs/51242721844)
  succeeded after rerunning `release / build (macos-latest)` (first attempt
  cancelled at 15m01s with `steps: []` due to runner provisioning timeout).
- Tag [`v0.7.6`](https://github.com/redtidev1918/DAViewer/releases/tag/v0.7.6)
  published (non-draft, non-prerelease) with all 5 assets; SHA-256 digests
  match across GitHub Release assets, `SHA256SUMS`, and `RELEASE-METADATA.json`:
  - `DAViewer-v0.7.6.apk`: `9d9e0ba39dbab7d233da4180d83f13afb6e464ae5feaa072023f31b044a6c3a6`
  - `DAViewer-v0.7.6-windows.zip`: `657567dfce929eefcc341c15d4f1029808a9e2640d709b6c1b86d991d6be59e7`
  - `DAViewer-v0.7.6-macos-unsigned-preview.zip`: `2ce6a88ff576ba9d29132efcf47109eaa77774819b4eae9b3a6ef9955e32b074`
- `Update download page` (`51248229051`) and `Deploy docs to Pages`
  (`51248260489`) succeeded; live `/download` and `/en/download` pages both
  display `v0.7.6` and link to all 3 platform assets.
- Evidence boundary: `Release Verified` is distinct from `Original Incident Verified`.
  The packaged Windows release ZIP was not re-run locally beyond the `915d881`
  candidate verification above, the original reported artwork remains untested,
  and audio output was not checked. Issues `#169` and `#156` remain open.
