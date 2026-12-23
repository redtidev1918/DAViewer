# REG-032 · Windows video playback and initialization errors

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

For the Windows candidate, the original artwork URL was unavailable. Use
the public [animation test! video](https://www.deviantart.com/nekupawz/art/animation-test%21-1309388955).
Confirm that the packaged app opens the detail view, shows moving video
frames and advances the timeline. Record the exact candidate and sample
alongside the result.
