# Windows libass: three statically linked dependencies

This covers the audited Windows x64 DLL only. It does not apply to the macOS
libass binary or complete the corresponding-source/relink obligations.

## Binary and build evidence

The Windows v0.7.7 ZIP includes `libass.dll` SHA-256
`0940fc116c124555ef1c7ba8aa1278262d2acce4e343a54c1a96ce7cd102c5de`, which exactly matches the DLL from the
[official Windows MDK 0.41.0 archive](https://github.com/wang-bin/mdk-sdk/releases/tag/v0.41.0).
Its `ass_library_version` export returns 0x01705000
([read without executing the DLL](https://github.com/redtidev1918/DAViewer/actions/runs/51590009184)).

The original devpkgs [Windows Release build job](https://github.com/wang-bin/devpkgs/actions/runs/46790088903/job/143150007025)
records the x64 linker inputs `projects/fribidi/libfribidi.lib`,
`src/freetype/freetype.lib` and `src/harfbuzz/harfbuzz.lib`.
The [devpkgs archive](https://github.com/wang-bin/devpkgs/actions/runs/46790088903/artifacts/15561024236)
was verified against its published SHA-256
`01732db8290f78d5eccb6da3704a9fe6eefcfbd726bb79d7ba1863530fd08d77`;
its x64 libass full-file SHA-256 is
`a2918918b3cddaae6905c67ec1f276000938480a10981709aed553263dadecd7`.
The two DLLs have different whole-file digests, but the `.text`, `.data`,
`.pdata`, `.rsrc` and `.reloc` sections are byte-identical. Only one
1 KiB `.rdata` chunk differs, where the PE debug directory resides; the
debug payload itself matches. Removing the debug metadata from the
Section-content comparison gives the same aggregate SHA-256
`193478972b5a5e0afd33d65c99b92dbb8e087e267dd667044dc0d2ab5d82807f`
([release-side inspection](https://github.com/redtidev1918/DAViewer/actions/runs/51598606591)).
This is a code/data match, not a claim of identical PE files. Package verification
continues to require the exact, unmodified shipped DLL hash.

## Locked source inputs

| Source | Bytes | Immutable source archive SHA-256 |
|---|---:|---|
| [libass af5f116d](https://codeload.github.com/wang-bin/libass/tar.gz/af5f116d243f060a708c82f0c6e3102a2270a336) | 410944 | `efd3992c26916a31f4f7a1a528dd977e72cee6c28fa32a3015d1326154490460` |
| [FreeType 37515cf5](https://codeload.github.com/freetype/freetype/tar.gz/37515cf56ba3349656049edbed89ffc6f6466f2d) | 2594500 | `9efee8b0508e142f38d1c7e2e192d3e5041aa4bbf6c2ab1a901518211f76a914` |
| [FriBidi b93119f5](https://codeload.github.com/fribidi/fribidi/tar.gz/b93119f5fdc7ea47672cc304c1455ffa6dfe7536) | 2161272 | `f309091695b3b0f2fd5f9caa7941d906ab08df9ab8f9931bf5ee674bc00b489b` |
| [HarfBuzz 35f656a1](https://codeload.github.com/harfbuzz/harfbuzz/tar.gz/35f656a1a2bab548ea7f54a6dd3fba2b09680d14) | 39011620 | `f4d39fc3216d82d01ba2a18ba03a05b69f60510585b764784224a5f51f372a38` |
| [devpkgs 4dd59247](https://codeload.github.com/wang-bin/devpkgs/tar.gz/4dd592477de9bb7ae53007c40d6037fabfc7ce4f) | 43798 | `6c2cb73e2b5946a10f683f3ce8faf78d8fda4575766e6b8e024750fa039da49b` |

FriBidi reports 1.0.13 because the
[devpkgs build configuration](https://github.com/wang-bin/devpkgs/blob/4dd592477de9bb7ae53007c40d6037fabfc7ce4f/projects/fribidi/CMakeLists.txt#L5-L15)
hardcodes that version. The actual producer log checks out the FriBidi
`b93119f5` source, whose
[configure.ac](https://github.com/fribidi/fribidi/blob/b93119f5fdc7ea47672cc304c1455ffa6dfe7536/configure.ac)
describes 1.0.17. Do not substitute the 1.0.13 source tag. The checked-out
FreeType and HarfBuzz describe 2.15.0 and 15.0.0 respectively.

The package includes the pinned upstream texts: FriBidi LGPL 2.1 (its
source also permits later versions), the FreeType Project License and
FreeType attribution, and the HarfBuzz top-level COPYING. HarfBuzz's own
notice directs readers to any applicable subdirectory terms; the top-level
notice is not proof concerning every enabled feature or embedded work.

## Generated Unicode data and relink preparation

The original x64 producer uses Visual Studio 2026 MSVC `14.52.37025`,
Windows SDK `10.0.26100.0`, NASM `2.16.01` and Ninja. Its CMake command is:

```text
cmake -DMIN_SIZE=1 -DWITH_LTO_STATIC=1 -DCMAKE_VERBOSE_MAKEFILE=1 -DUSE_ARC=0 -GNinja -DBUILD_WOLFSSL=0 -DBUILD_VALD=1 -DBUILD_LIBASS=1 -DBUILD_DAV1D=1 -DFRIBIDI_GENTAB=1 -DCMAKE_SYSTEM_PROCESSOR=x64 -DCMAKE_SYSTEM_VERSION=6.0 -Bbuild/x64 -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=install/x64 .
cmake --build build/x64
cmake --install build/x64
```

The pinned [FriBidi CMake generator](https://github.com/wang-bin/devpkgs/blob/4dd592477de9bb7ae53007c40d6037fabfc7ce4f/projects/fribidi/fribidi-gen.cmake)
reads data from the matched FriBidi tree. Its
[Unicode data README](https://github.com/fribidi/fribidi/blob/b93119f5fdc7ea47672cc304c1455ffa6dfe7536/gen.tab/unidata/ReadMe.txt)
identifies Unicode Character Database 18.0.0 and refers to Unicode's own
[terms](https://www.unicode.org/terms_of_use.html); the
[Unicode License V3](https://www.unicode.org/license.txt) needs its own
attribution check for the generated tables. This draft does not package
that notice yet.

## Release remains blocked on corresponding source and relinking

The production producer links FriBidi statically into libass. The notice
does not supply a way to relink against modified FriBidi. Reconstruct and
verify the producer's Windows x64 libass build with the pinned source and
effective options, account for remaining enabled/static inputs, and provide
the matching source and appropriate relinking materials and instructions
before distributing a new package. macOS native dependencies and the optional
vendor wrappers need their separate evidence.
