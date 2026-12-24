"""Check desktop archives pair the audited FFmpeg binary with its notice."""
import hashlib
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
AUDITED = {
    "macos": (
        "DAViewer.app/Contents/Frameworks/mdk.framework/Versions/A/libffmpeg.9.dylib",
        "c3ef46634fcbdee9cdefcb570b5c13f6decb3ce827e2429e37f983bdec308700",
        "macOS-FFmpeg-NOTICE.txt",
    ),
    "windows": (
        "ffmpeg-9.dll",
        "b119ae1ccea8ad6fb76971d77930937593903711f4ce872e9907da86cf9f6dbd",
        "Windows-FFmpeg-NOTICE.txt",
    ),
}
LGPL_SOURCE_GIT_BLOB = "40924c2a6da76a2b0c639f6fe7ef0b2d095a6adb"


def verify_archive(platform, path):
    binary, expected_sha256, notice = AUDITED[platform]
    license_path = ROOT / "licenses" / "FFmpeg-LGPL-2.1.txt"
    license_data = license_path.read_bytes()
    blob = b"blob " + str(len(license_data)).encode("ascii") + b"\0" + license_data
    if hashlib.sha1(blob).hexdigest() != LGPL_SOURCE_GIT_BLOB:
        raise ValueError("The LGPL text is not the verified upstream FFmpeg license file.")
    expected_notices = {
        "LICENSE-FFmpeg-LGPL-2.1.txt": license_data,
        notice: (ROOT / "licenses" / notice).read_bytes(),
    }
    with zipfile.ZipFile(path) as archive:
        expected = (binary, *expected_notices)
        for name in expected:
            if archive.namelist().count(name) != 1:
                raise ValueError(f"Expected one desktop ZIP entry: {name}")
        if hashlib.sha256(archive.read(binary)).hexdigest() != expected_sha256:
            raise ValueError("Bundled desktop FFmpeg has changed; re-audit before updating its notice.")
        for name, data in expected_notices.items():
            if archive.read(name) != data:
                raise ValueError(f"Incorrect notice in desktop ZIP: {name}")


if __name__ == "__main__":
    try:
        verify_archive(sys.argv[1], sys.argv[2])
    except (ValueError, OSError, zipfile.BadZipFile) as error:
        raise SystemExit(str(error)) from error
    print("Verified the audited desktop FFmpeg binary and the included LGPL notice.")
