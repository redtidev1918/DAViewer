# Windows v0.7.7: FFmpeg source provenance

This records evidence for the Windows x64 FFmpeg DLL, not for the whole
package. It is not a complete corresponding-source distribution. It does not
apply to the macOS FFmpeg build, the remaining MDK components, or vendor SDKs.

## Match to the shipped binary

- DAViewer release ZIP: `DAViewer-v0.7.7-windows.zip` at the
  [original release](https://github.com/redtidev1918/DAViewer/releases/tag/v0.7.7).
- Shipped `ffmpeg-9.dll` SHA-256:
  `b119ae1ccea8ad6fb76971d77930937593903711f4ce872e9907da86cf9f6dbd`.
  This is an exact match to the member in the
  [official MDK 0.41.0 Windows x64 archive](https://github.com/wang-bin/mdk-sdk/releases/tag/v0.41.0).
  See the [member comparison](https://github.com/redtidev1918/DAViewer/actions/runs/51586706808).
- The DLL reports `git-2026-12-13-e061d2c-avbuild` and LGPL 2.1 or later.
  [Historical ZIP and version inspection](https://github.com/redtidev1918/DAViewer/actions/runs/51586157219).
- The corresponding upstream avbuild [VS2026 lite build job](https://github.com/wang-bin/avbuild/actions/runs/49101153666/job/151039359615)
  produced [artifact 16671246767](https://github.com/wang-bin/avbuild/actions/runs/49101153666/artifacts/16671246767).
  Outer archive SHA-256: `0780d3b5a549fa68cea1b121de51025e52f029de1e71cbe0e642e9c30b90ab7f`.
- The x64 DLL from that avbuild artifact has a different whole-file SHA-256
  (`37d5d3fc14daf67e23c414f9f789c657e2359a822dafa7614e37beaba2438a97`).
  Its PE CodeView RSDS GUID and age match
  (`7504cb7d332ea645a72ef7adfe37a8cc01000000` in file-byte order), and its
  `.text`, `.rdata`, and `.data` sections match by SHA-256. The
  [MDK-side section measurement](https://github.com/redtidev1918/DAViewer/actions/runs/51587320316)
  documents that comparison.

## Identified source and build inputs

- FFmpeg base: [e061d2c014da9bb10af4b13179a78c940ec5a70c](https://github.com/FFmpeg/FFmpeg/tree/e061d2c014da9bb10af4b13179a78c940ec5a70c).
- avbuild source, patch directories and workflow:
  [54cf5be0f87daaa4c9aca3d0c1d1f529382dea2b](https://github.com/wang-bin/avbuild/tree/54cf5be0f87daaa4c9aca3d0c1d1f529382dea2b).
  The Windows lite job applied the `master` patch set and the common
  patches; its log includes skipped and rejected hunks. Preserve the
  exact application result rather than assuming every patch was applied.
- Upstream artifact members:
  `ffmpeg-master-windows-desktop-vs2026-lite/config-x64.txt`
  SHA-256 `48cd41030efec43874d9a04def3a0cb906ed808f9be684b28f0a966ab96558e2`,
  and `COPYING.LGPLv2.1` SHA-256
  `37828f96b745455c387a19946bc005b5e0b7c4cef782bbd67e9de5130d7d0bdc`.
- The upstream job log records AMF headers 1.5.3 and source checkout
  versions of [Vulkan-Headers](https://github.com/KhronosGroup/Vulkan-Headers/tree/450bd2232225d6c7728a4108055ac2e37cef6475)
  and [gas-preprocessor](https://github.com/FFmpeg/gas-preprocessor/tree/f85b94087d168564b777877dfb3a0eeea3d57678).
  The final NVENC headers checkout was
  [f2053071ea93137255b6dcf42e9b4c9e0965a44e](https://github.com/FFmpeg/nv-codec-headers/tree/f2053071ea93137255b6dcf42e9b4c9e0965a44e),
  not the earlier submodule revision.

## Still needed before distributing a new build

The configure command requested shared FFmpeg, oneVPL and the libcurl
protocol. The successful upstream configure lists libmfx and libvpl among
its resolved hardware-acceleration libraries and reports it disabled
`libcurl_protocol` because its dependencies were not satisfied. The
inspected PE import table lists Microsoft platform and C/C++ runtime DLLs,
but no separately imported oneVPL or curl DLL. In particular, the requested
libcurl flag alone is not evidence that curl was included. The exact
oneVPL/libmfx linkage and relevant versions still need evidence.
The upstream job pulled unpinned dependency
archives (`dep.7z` and a `libmdk-dep.zip` nightly) and did not record
their digests. Confirm the actual linked inputs and their source and
notices, preserve the applied patch result, and provide the corresponding
source and build materials through a durable release location. The logs
and expiring artifact links alone do not satisfy that delivery.
