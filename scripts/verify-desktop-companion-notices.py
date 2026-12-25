"""Verify the exact desktop companion libraries and their own license notices."""
import argparse
import hashlib
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MDK_APP = "DAViewer.app/Contents/Frameworks/mdk.framework/Versions/A/"
NOTICES = {
    "libass": ("libass-ISC.txt", "3ff0e11457a6edccfab065cae0f905a6e1ed80ee"),
    "dav1d": ("dav1d-BSD-2-Clause.txt", "8d4d6418c1ab4adf0a05bddfc11182216d5238a1"),
    "oneVPL": ("oneVPL-MIT.txt", "4e66ab4cc8efac2c57f22e1c6fb78ee91321a9e7"),
    "FriBidi": ("FriBidi-LGPL-2.1.txt", "f6683e74e0f0130f246dbf7054f4cacc88ca84b0"),
    "FreeType": ("FreeType-FTL.txt", "b9e8cbd66ffff526113350953f4a2f4252a92f49"),
    "FreeType-attribution": ("FreeType-Attribution.txt", "95b9b230baf5ed0bbccaee1a3f58b75c6863587a"),
    "HarfBuzz": ("HarfBuzz-COPYING.txt", "1dd917e9f2e72167de69e3b5dadbc4e7db417da1"),
}
SHIPPED = {
    "macos": {
        "libass": (MDK_APP + "libass.dylib", "cca30310a2aec1651314a50ed2da082e1c2890d89a8173163c5bcfe38fe0d3a1"),
        "dav1d": (MDK_APP + "libdav1d.dylib", "89edf51c73a4248ff42fbb25213b7be0557f103fe0f5ff58c2aaeb9f8923a475"),
    },
    "windows": {
        "libass": ("libass.dll", "0940fc116c124555ef1c7ba8aa1278262d2acce4e343a54c1a96ce7cd102c5de"),
        # These components are statically linked into the audited Windows libass build.
        "FriBidi": ("libass.dll", "0940fc116c124555ef1c7ba8aa1278262d2acce4e343a54c1a96ce7cd102c5de"),
        "FreeType": ("libass.dll", "0940fc116c124555ef1c7ba8aa1278262d2acce4e343a54c1a96ce7cd102c5de"),
        "FreeType-attribution": ("libass.dll", "0940fc116c124555ef1c7ba8aa1278262d2acce4e343a54c1a96ce7cd102c5de"),
        "HarfBuzz": ("libass.dll", "0940fc116c124555ef1c7ba8aa1278262d2acce4e343a54c1a96ce7cd102c5de"),
        # Statically linked into this specific FFmpeg build, not a standalone DLL.
        "oneVPL": ("ffmpeg-9.dll", "b119ae1ccea8ad6fb76971d77930937593903711f4ce872e9907da86cf9f6dbd"),
    },
}


def exact_notice(component):
    source, expected = NOTICES[component]
    data = (ROOT / "licenses" / source).read_bytes()
    blob = b"blob " + str(len(data)).encode("ascii") + b"\0" + data
    if hashlib.sha1(blob).hexdigest() != expected:
        raise ValueError(f"Unverified notice text for {component}.")
    return f"LICENSE-{component}.txt", data


def process(mode, platform, out):
    if mode == "stage":
        for component in SHIPPED[platform]:
            name, data = exact_notice(component)
            (out / name).write_bytes(data)
        return
    with zipfile.ZipFile(out) as archive:
        entries = archive.namelist()
        verified_binary_digests = {}
        for component, (binary, digest) in SHIPPED[platform].items():
            name, data = exact_notice(component)
            if entries.count(binary) != 1:
                raise ValueError(f"Expected one desktop ZIP entry: {binary}")
            if binary not in verified_binary_digests:
                verified_binary_digests[binary] = hashlib.sha256(archive.read(binary)).hexdigest()
            if verified_binary_digests[binary] != digest:
                raise ValueError(f"Bundled {component} (in {binary}) has changed; re-audit its notice.")
            if entries.count(name) != 1 or archive.read(name) != data:
                raise ValueError(f"Missing or incorrect notice in desktop ZIP: {name}")
            print(f"Verified {component} provenance hash and accompanying notice.")


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("mode", choices=("stage", "verify"))
    cli.add_argument("platform", choices=SHIPPED)
    cli.add_argument("output", type=Path)
    args = cli.parse_args()
    try:
        process(args.mode, args.platform, args.output)
    except (ValueError, OSError, zipfile.BadZipFile) as error:
        raise SystemExit(str(error)) from error
