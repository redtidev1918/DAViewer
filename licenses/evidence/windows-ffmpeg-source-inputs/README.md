# Windows FFmpeg 9: identified source inputs for DAViewer v0.7.7

This SHA-verified input bundle is not itself a complete corresponding-source
distribution and does not authorize binary releases. It is only for the
Windows build git-2026-12-13-e061d2c-avbuild. It is not applicable to the
macOS FFmpeg binary.

Run from the repository root on Linux or WSL with Python 3.12+ and GNU patch:

    python scripts/build-windows-ffmpeg-source-inputs.py path/to/DAViewer-v0.7.7-windows-ffmpeg-identified-source-inputs.zip

The output contains pinned FFmpeg source, the matching avbuild workflow,
patches and build scripts, the matched oneVPL source and identified build
headers/tools, the exact configure-record artifact and its manifest.
Source tarballs retain their upstream licensing. The included LGPL 2.1
file is the FFmpeg license text; the avbuild inputs and other projects
carry their own licenses. No application binaries, SDK binaries or
recordings are included.

Evidence: [matched upstream Windows job](https://github.com/wang-bin/avbuild/actions/runs/49101153666/job/151039359615),
[DAViewer historical inspection](https://github.com/redtidev1918/DAViewer/actions/runs/51586157219),
and [DAViewer Windows evidence record](../windows-ffmpeg-v0.7.7.md).
The configure record is from the original upstream artifact, not generated
by guessing from the shipped filename.
The builder also replays the original 41 patch outcomes (including original
skips/rejects), checks the patched regular-source-file inventory, and includes
the resulting tree under `FFmpeg-replayed-patch-stage.tar.gz`. That is the
verified source patch phase, not a rebuilt binary or subsequent configure output.

To close source delivery, identify and verify the remaining dependency archive inputs, including
the original `dep.7z` and any remaining linked source needed to rebuild. Check static-link obligations
and the availability of the source/build instructions. Provide the
completed corresponding source through a durable release location. This
script deliberately does not fetch mutable "nightly" inputs or upload
anything.
