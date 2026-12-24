"""Replay only the patch phase with the recorded GNU patch options."""
import hashlib
import io
import json
import re
import subprocess
import sys
import tarfile
import tempfile
import zipfile
from pathlib import Path

EVENT_PREFIX = re.compile(r"^(?:patching file |Hunk #|[0-9]+ out of [0-9]+ hunks|Reversed \(|Can't find file )")
repo = Path(__file__).resolve().parent.parent
record = json.loads((repo / "licenses/evidence/windows-ffmpeg-source-inputs/avbuild-expected-patch-events.json").read_bytes())
with tempfile.TemporaryDirectory() as temp, zipfile.ZipFile(sys.argv[1]) as bundle:
    root = Path(temp)
    repos = {}
    for name in ("avbuild", "FFmpeg"):
        top = root / name
        top.mkdir()
        with tarfile.open(fileobj=io.BytesIO(bundle.read(f"identified-source/{name}.tar.gz")), mode="r:gz") as archive:
            archive.extractall(top, filter="data")
        repos[name], = top.iterdir()
    patch_root = repos["avbuild"] / "patches"
    src = repos["FFmpeg"]
    failures = []
    planned = []
    for label in ("master", "common"):
        for patch in sorted((patch_root / label).rglob("*.patch")):
            name = patch.relative_to(patch_root).as_posix()
            planned.append(name)
            flags = ["-p1", "-N"] if label == "master" else ["-p1", "-t", "-N"]
            run = subprocess.run(["patch", *flags], cwd=src, input=patch.read_bytes(),
                                 stderr=subprocess.STDOUT, stdout=subprocess.PIPE, check=False)
            events = [line.strip() for line in run.stdout.decode(errors="replace").splitlines()
                      if EVENT_PREFIX.match(line.strip())]
            print(name, f"exit={run.returncode}", len(events))
            expected = record.get(name)
            if events != expected:
                print("Expected", expected, "Actual", events)
                failures.append(name)
    assert planned == list(record), "patch set or order differs"
    if failures:
        raise SystemExit("Patch outcome comparison differs: " + ", ".join(failures))
    inventory = hashlib.sha256()
    for path in sorted(src.rglob("*")):
        if path.is_file() and not path.is_symlink() and not path.name.endswith((".rej", ".orig")):
            inventory.update(path.relative_to(src).as_posix().encode() + bytes(1))
            inventory.update(hashlib.sha256(path.read_bytes()).digest())
    print("All", len(planned), "patch outcomes match the original build transcript.")
    print("Patched regular-source-file inventory SHA-256:", inventory.hexdigest())
