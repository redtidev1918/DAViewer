"""Assemble only the verified Windows FFmpeg source inputs; never distribute."""
import argparse
import gzip
import hashlib
import io
import json
import re
import subprocess
import tarfile
import tempfile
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


def replay_patch_tree(entries, record):
    expression = re.compile(
        r"^(?:patching file |Hunk #|[0-9]+ out of [0-9]+ hunks|Reversed \(|Can't find file )"
    )
    expected_inventory = "1bbea6d903f0b1a2500a69553bfadd39c36b6e6bbaa25917de68453d89f98a49"
    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory)
        trees = {}
        for name in ("avbuild", "FFmpeg"):
            top = root / name
            top.mkdir()
            with tarfile.open(fileobj=io.BytesIO(entries[f"identified-source/{name}.tar.gz"]), mode="r:gz") as archive:
                archive.extractall(top, filter="data")
            trees[name], = top.iterdir()
        patch_root = trees["avbuild"] / "patches"
        src = trees["FFmpeg"]
        expected_names = list(record)
        patch_names = []
        for label in ("master", "common"):
            for path in sorted((patch_root / label).rglob("*.patch")):
                name = path.relative_to(patch_root).as_posix()
                patch_names.append(name)
                flags = ["-p1", "-N"] if label == "master" else ["-p1", "-t", "-N"]
                run = subprocess.run(["patch", *flags], cwd=src, input=path.read_bytes(),
                                     stderr=subprocess.STDOUT, stdout=subprocess.PIPE, check=False)
                events = [line for line in run.stdout.decode(errors="replace").splitlines()
                          if expression.match(line)]
                if events != record.get(name):
                    raise ValueError(f"Patch outcome diverges from original avbuild transcript: {name}")
        if patch_names != expected_names:
            raise ValueError("Patch set or order differs from the original avbuild transcript.")
        # GNU patch may leave diagnostic rejects/backups. They were not source inputs.
        paths = [p for p in sorted(src.rglob("*")) if not p.name.endswith((".rej", ".orig"))]
        inventory = hashlib.sha256()
        for path in paths:
            if path.is_file() and not path.is_symlink():
                inventory.update(path.relative_to(src).as_posix().encode() + bytes(1))
                inventory.update(hashlib.sha256(path.read_bytes()).digest())
        if inventory.hexdigest() != expected_inventory:
            raise ValueError("Replayed source file inventory differs from the audited replay.")
        output = io.BytesIO()
        with gzip.GzipFile(fileobj=output, mode="wb", mtime=0) as compressed:
            with tarfile.open(fileobj=compressed, mode="w") as result:
                for path in paths:
                    name = "FFmpeg-replayed/" + path.relative_to(src).as_posix()
                    info = result.gettarinfo(str(path), name)
                    info.uid = info.gid = info.mtime = 0
                    info.uname = info.gname = ""
                    if info.isfile():
                        with path.open("rb") as data:
                            result.addfile(info, data)
                    else:
                        result.addfile(info)
        print(f"Replayed all {len(patch_names)} original avbuild patch outcomes: {inventory.hexdigest()}")
        return output.getvalue()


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
    patch_events = (INPUTS / "avbuild-expected-patch-events.json").read_bytes()
    entries["avbuild-expected-patch-events.json"] = patch_events
    entries["FFmpeg-replayed-patch-stage.tar.gz"] = replay_patch_tree(entries, json.loads(patch_events))
    with zipfile.ZipFile(args.output, "x") as result:
        for name, data in sorted(entries.items()):
            result.writestr(zipfile.ZipInfo(name), data)
    print("Wrote verified source inputs only; remaining corresponding-source evidence is still required.")


if __name__ == "__main__":
    main()
