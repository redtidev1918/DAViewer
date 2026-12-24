"""Assemble only the verified Windows FFmpeg source inputs; never distribute."""
import argparse
import hashlib
import json
import urllib.request
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
INPUTS = ROOT / "licenses" / "evidence" / "windows-ffmpeg-source-inputs"
INPUT_RECORD = {
    "avbuild-config-x64.txt": "48cd41030efec43874d9a04def3a0cb906ed808f9be684b28f0a966ab96558e2",
    "FFmpeg-LGPL-2.1.txt": "246041b6ecf9bc32d718a62c57877c78b5eb397b6467e74ed7ae2626ab189c30",
}


def exact_input(name, data, sha256):
    if hashlib.sha256(data).hexdigest() != sha256:
        raise ValueError(f"Input does not match the audited source record: {name}")
    return data


def fetch(name, item):
    request = urllib.request.Request(item["url"], headers={"User-Agent": "DAViewer-source-evidence"})
    limit = item["bytes"] if "bytes" in item else item["max_bytes"]
    with urllib.request.urlopen(request, timeout=90) as response:
        data = response.read(limit + 1)
    if len(data) > limit or ("bytes" in item and len(data) != limit):
        raise ValueError(f"Source archive size changed: {name}")
    return exact_input(name, data, item["sha256"])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    if args.output.exists():
        raise SystemExit(f"Output already exists: {args.output}")
    manifest = (INPUTS / "archives.json").read_bytes()
    config = exact_input("avbuild-config-x64.txt", (INPUTS / "avbuild-config-x64.txt").read_bytes(), INPUT_RECORD["avbuild-config-x64.txt"])
    lgpl = exact_input("FFmpeg-LGPL-2.1.txt", (ROOT / "licenses" / "FFmpeg-LGPL-2.1.txt").read_bytes(), INPUT_RECORD["FFmpeg-LGPL-2.1.txt"])
    entries = {
        "README.txt": (INPUTS / "README.md").read_bytes(),
        "archives.json": manifest,
        "avbuild-config-x64.txt": config,
        "LICENSE-FFmpeg-LGPL-2.1.txt": lgpl,
    }
    for name, item in sorted(json.loads(manifest).items()):
        entries[f"identified-source/{name}.tar.gz"] = fetch(name, item)
        print(f"Verified pinned source archive: {name}")
    with zipfile.ZipFile(args.output, "x") as result:
        for name, data in sorted(entries.items()):
            result.writestr(zipfile.ZipInfo(name), data)
    print("Wrote verified source inputs only; remaining corresponding-source evidence is still required.")


if __name__ == "__main__":
    main()
