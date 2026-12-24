# Desktop companion license evidence

These notices cover the named components themselves. They do not grant
permissions for other MDK components or complete the corresponding-source
obligations of FFmpeg and other dependencies.

- Windows x64: the audited FFmpeg DLL statically incorporates oneVPL.
  See the [matching build and PDB evidence](windows-ffmpeg-v0.7.7.md).
  The companion copyright text comes from
  [oneVPL at 3a3ca48d](https://github.com/wang-bin/oneVPL/blob/3a3ca48d176ceb9733c2ea81d4f16a17d6c1702c/LICENSE).
  The FFmpeg DLL hash is the same audit boundary for this notice.
- macOS and Windows: libass 0.17.5. The matching Mach-O lists that dylib
  version and the matching PE export `ass_library_version` returns
  `0x01705000`, which matches the
  [tagged libass header](https://github.com/libass/libass/blob/0.17.5/libass/ass.h).
  The exact [ISC notice](https://github.com/libass/libass/blob/0.17.5/COPYING)
  is included. See [macOS evidence](https://github.com/redtidev1918/DAViewer/actions/runs/51588058557)
  and [Windows evidence](https://github.com/redtidev1918/DAViewer/actions/runs/51590009184).
  FriBidi 1.0.13 and HarfBuzz identifiers are present in the binaries;
  this notice does not identify or cover all libass dependencies.
- macOS: dav1d 1.5.4 reports `1.5.4-0-g54706fc6` and its Mach-O
  dependency list only identifies the system libSystem as a direct
  dependency. The exact [BSD text](https://github.com/videolan/dav1d/blob/54706fc6/COPYING)
  matches the official 1.5.4 source. The inspected Windows v0.7.7 ZIP
  does not carry a separate dav1d library.
