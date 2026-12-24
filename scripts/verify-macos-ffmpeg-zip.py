"""Check that the macOS archive pairs the audited FFmpeg binary with its notice."""
import hashlib
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
FFMPEG_BINARY = "DAViewer.app/Contents/Frameworks/mdk.framework/Versions/A/libffmpeg.9.dylib"
FFMPEG_SHA256 = "c3ef46634fcbdee9cdefcb570b5c13f6decb3ce827e2429e37f983bdec308700"
LGPL_SOURCE_GIT_BLOB = "40924c2a6da76a2b0c639f6fe7ef0b2d095a6adb"


def verify_archive(path):
    license_path = ROOT / "licenses" / "FFmpeg-LGPL-2.1.txt"
    license_data = license_path.read_bytes()
    blob = b"blob " + str(len(license_data)).encode("ascii") + b"\0" + license_data
    if hashlib.sha1(blob).hexdigest() != LGPL_SOURCE_GIT_BLOB:
        raise ValueError("The LGPL text is not the verified upstream FFmpeg license file.")
    expected_notices = {
        "LICENSE-FFmpeg-LGPL-2.1.txt": license_data,
        "macOS-FFmpeg-NOTICE.txt": (ROOT / "licenses" / "macOS-FFmpeg-NOTICE.txt").read_bytes(),
    }
    with zipfile.ZipFile(path) as archive:
        expected = (FFMPEG_BINARY, *expected_notices)
        for name in expected:
            if archive.namelist().count(name) != 1:
                raise ValueError(f"Expected one macOS ZIP entry: {name}")
        if hashlib.sha256(archive.read(FFMPEG_BINARY)).hexdigest() != FFMPEG_SHA256:
            raise ValueError("Bundled macOS FFmpeg has changed; re-audit before updating its notice.")
        for name, data in expected_notices.items():
            if archive.read(name) != data:
                raise ValueError(f"Incorrect notice in macOS ZIP: {name}")


if __name__ == "__main__":
    try:
        verify_archive(sys.argv[1])
    except (ValueError, OSError, zipfile.BadZipFile) as error:
        raise SystemExit(str(error)) from error
    print("Verified the audited macOS FFmpeg binary and the included LGPL notice.")
