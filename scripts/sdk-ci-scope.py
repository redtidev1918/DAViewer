#!/usr/bin/env python3
"""Fail closed: skip the pinned-source SDK build only for a pure version bump."""

import json
import re
import subprocess
import sys

VERSION = re.compile(r"^version: ([0-9]+\.[0-9]+\.[0-9]+)\+[0-9]+$", re.M)
CORE = {"pubspec.yaml", ".release-please-manifest.json"}
HEX_SHA = re.compile(r"[0-9a-f]{40}")


def allowed(path):
    return path in CORE or path == "CHANGELOG.md" or re.fullmatch(
        r"\.github/release-notes/[0-9]+\.[0-9]+\.[0-9]+\.md", path
    )


def version_only(paths, old_pub, new_pub, old_manifest, new_manifest):
    paths = set(paths)
    if not CORE <= paths or not all(allowed(p) for p in paths):
        return False
    old = list(VERSION.finditer(old_pub))
    new = list(VERSION.finditer(new_pub))
    if len(old) != 1 or len(new) != 1 or old[0][1] == new[0][1]:
        return False
    if VERSION.sub("version: [release]", old_pub) != VERSION.sub(
        "version: [release]", new_pub
    ):
        return False
    before = json.loads(old_manifest)
    after = json.loads(new_manifest)
    if not isinstance(before, dict) or not isinstance(after, dict):
        return False
    return (
        before.get(".") == old[0][1]
        and after.get(".") == new[0][1]
        and {**before, ".": new[0][1]} == after
    )


def git(*args):
    return subprocess.check_output(["git", *args], encoding="utf-8")


def classify(base, head):
    if not HEX_SHA.fullmatch(base) or not HEX_SHA.fullmatch(head):
        return "full"
    try:
        paths = git("diff", "--name-only", "-z", "--no-renames", base, head)
        paths = paths.rstrip("\0").split("\0")
        if not CORE <= set(paths) or not all(allowed(p) for p in paths):
            return "full"
        return (
            "version-only"
            if version_only(
                paths,
                git("show", f"{base}:pubspec.yaml"),
                git("show", f"{head}:pubspec.yaml"),
                git("show", f"{base}:.release-please-manifest.json"),
                git("show", f"{head}:.release-please-manifest.json"),
            )
            else "full"
        )
    except (subprocess.SubprocessError, OSError, ValueError):
        return "full"


def self_test():
    before = "version: 0.7.7+3000\nname: daviewer\n"
    after = "version: 0.7.8+3001\nname: daviewer\n"
    old = '{".":"0.7.7"}'
    new = '{".":"0.7.8"}'
    assert version_only(CORE | {"CHANGELOG.md"}, before, after, old, new)
    assert not version_only(CORE | {"pubspec.lock"}, before, after, old, new)
    assert not version_only(CORE | {".github/workflows/release.yml"}, before, after, old, new)
    assert not version_only(CORE | {"lib/main.dart"}, before, after, old, new)
    assert not version_only(CORE, before, after + "dependencies: {}\n", old, new)
    assert not version_only(CORE, before, after, old, old)
    assert not version_only(CORE, before, after, old, '{".":"0.7.8","other":"1"}')
    assert not version_only({"pubspec.yaml"}, before, after, old, new)
    assert classify("bad", "input") == "full"


if __name__ == "__main__":
    if sys.argv[1:] == ["--self-test"]:
        self_test()
        print("SDK CI scope checks passed")
    elif len(sys.argv) == 3:
        print(classify(*sys.argv[1:]))
    else:
        print("full")
