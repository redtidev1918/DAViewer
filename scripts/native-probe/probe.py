import json, os, re, hashlib, sys, urllib.request, subprocess, zipfile
from pathlib import Path
from urllib.parse import urljoin, urlsplit
from urllib.request import url2pathname

windows = sys.platform == "win32"
if sys.argv[1] == "prepare":
    if windows:
        config = Path(".dart_tool/package_config.json").resolve()
        pkg = next(p for p in json.loads(config.read_text(encoding="utf-8"))["packages"] if p["name"] == "fvp")
        root = Path(url2pathname(urlsplit(urljoin(config.as_uri(), pkg["rootUri"])).path))
        expected = "e492fd45f3a6828e44f75ce665708c9040abaa60602605437b71c95c714808e3"
        link = "https://github.com/wang-bin/mdk-sdk/releases/download/v0.39.0/mdk-sdk-windows-x64-vs2026.7z"
        with urllib.request.urlopen(link, timeout=90) as response:
            data = response.read()
        assert hashlib.sha256(data).hexdigest() == expected, "upstream SDK digest mismatch"
        (root / "windows" / "mdk-sdk-windows-x64.7z").write_bytes(data)
        with open(os.environ["GITHUB_ENV"], "a", encoding="utf-8") as out:
            out.write("FVP_DEPS_SHA256=" + expected + "\n")
        print("Verified official Windows x64 SDK archive:", expected)
    else:
        target = Path("macos/Podfile")
        text = target.read_text()
        assert text.count("  use_frameworks!\n") == 1
        target.write_text(text.replace("  use_frameworks!\n", "  use_frameworks!\n  pod 'mdk', :podspec => '../scripts/native-probe/mdk.podspec.json'\n"))
    sys.exit()

if windows:
    config = Path(".dart_tool/package_config.json").resolve()
    pkg = next(p for p in json.loads(config.read_text(encoding="utf-8"))["packages"] if p["name"] == "fvp")
    root = Path(url2pathname(urlsplit(urljoin(config.as_uri(), pkg["rootUri"])).path))
    stamp = root / "windows" / "mdk-sdk" / ".fvp-deps.sha256"
    assert stamp.read_text().strip() == os.environ["FVP_DEPS_SHA256"]
    for p in stamp.parent.rglob("*"):
        if p.is_file() and re.search(r"license|copying|notice", p.name, re.I):
            print("SDK notice file:", p.relative_to(stamp.parent))
else:
    lock = Path("macos/Podfile.lock").read_text()
    assert "mdk (0.39.0)" in lock and ":podspec: \"../scripts/native-probe/mdk.podspec.json\"" in lock, lock
    print("CocoaPods resolved:", [line for line in lock.splitlines() if "mdk" in line or "native-probe" in line])
    for p in Path("macos/Pods/mdk").rglob("*"):
        if p.is_file() and re.search(r"license|copying|notice", p.name, re.I):
            print("SDK notice file:", p.relative_to("macos/Pods/mdk"))
archive = next(Path("dist/release").glob("*.zip"))
with zipfile.ZipFile(archive) as z:
    for entry in z.infolist():
        key = entry.filename.lower()
        if not entry.file_size or not (key.endswith((".dll", ".dylib")) or re.search(r"framework/versions/[^/]+/(?:mdk|fvp)$", key)):
            continue
        data = z.read(entry)
        print("Bundle file:", entry.filename, hashlib.sha256(data).hexdigest())
        if "ffmpeg" in key or re.search(r"avcodec|avutil", key):
            for raw in re.findall(rb"[ -~]{20,}", data):
                if b"--enable-" in raw or b"ffmpeg version " in raw or b"configuration: " in raw:
                    print("Embedded version/config:", raw[:1500].decode("ascii"))
