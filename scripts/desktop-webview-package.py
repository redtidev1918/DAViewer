#!/usr/bin/env python3
"""Stage and verify desktop platform-WebView notices. Historical codec tools are separate."""

import json
import re
import sys
import zipfile
from pathlib import Path, PurePosixPath
from urllib.parse import urljoin, urlsplit
from urllib.request import url2pathname
from xml.etree import ElementTree

PLATFORM_PLUGIN = {"windows": ("flutter_inappwebview_windows", "0.6.0"),
                   "macos": ("flutter_inappwebview_macos", "1.1.2")}
DART_PACKAGES = (("flutter_inappwebview", "6.1.5"),
                 ("flutter_inappwebview_platform_interface", "1.3.0+1"),
                 ("flutter_inappwebview_internal_annotations", "1.3.0"))
WEBVIEW_SDK = "Microsoft.Web.WebView2"
WEBVIEW_VERSION = "1.0.2792.45"
WIL_SDK = "Microsoft.Windows.ImplementationLibrary"
WIL_VERSION = "1.0.231216.1"
LOADER_SOURCE = "build/native/x64/WebView2Loader.dll"
OLD_PAYLOAD = re.compile(
    r"^(?:lib)?(?:fvp|mdk|ffmpeg|libass|ass|dav1d|avcodec|avformat|avutil|avfilter|"
    r"avdevice|swscale|swresample|postproc|braw|blackmagicraw|r3d|redsdk|reddecode|"
    r"redr3d|nvjpeg2k|nvjp2k)(?:[-_.0-9]|$)", re.I
)
EMBEDDED_ENGINE = {"msedgewebview2.exe", "msedgewebview2setup.exe",
                   "microsoftedgewebview2setup.exe"}


def flutter_license(name, version, packages, config, lock):
    locked = re.search(rf"^  {re.escape(name)}:\n((?:^    .*\n)+)", lock, re.M)
    if not locked or not re.search(rf'^    version: "{re.escape(version)}"$', locked[1], re.M):
        raise SystemExit(f"{name} lock changed: review the new package notices")
    uri = urlsplit(urljoin(config.as_uri(), packages[name]["rootUri"]))
    if uri.scheme != "file" or uri.netloc:
        raise SystemExit(f"{name} is not resolved from a local pub cache")
    root = Path(url2pathname(uri.path))
    if root.name != f"{name}-{version}":
        raise SystemExit(f"{name}: package config does not use the reviewed hosted version")
    return (root / "LICENSE").read_bytes()


def nuget_notice(name, version, loader=None):
    sdk_dir = Path("build/windows/x64/packages") / name
    archives = sorted(sdk_dir.glob("*.nupkg"))
    if len(archives) != 1:
        raise SystemExit(f"Expected one exact NuGet archive for {name}, found: {archives}")
    with zipfile.ZipFile(archives[0]) as package:
        meta = ElementTree.fromstring(package.read(f"{name}.nuspec")).find("{*}metadata")
        if meta is None or meta.findtext("{*}id") != name or meta.findtext("{*}version") != version:
            raise SystemExit(f"SDK differs from reviewed version {name} {version}")
        license_entry = meta.find("{*}license")
        if license_entry is not None and license_entry.get("type") == "file" and license_entry.text:
            notice = package.read(license_entry.text)
        else:
            # Some WebView2 releases reference the external terms in the nuspec
            # but still ship the SDK's full text in this exact NuGet archive.
            candidates = [p for p in package.namelist()
                          if p.lower() in {"license", "license.txt", "license.md"}]
            if len(candidates) != 1:
                raise SystemExit(f"No unambiguous bundled license in {name} {version}")
            notice = package.read(candidates[0])
        if loader is not None and loader.read_bytes() != package.read(LOADER_SOURCE):
            raise SystemExit("Packaged WebView2Loader.dll does not match the reviewed x64 SDK")
        return notice


def names_and_notices(platform, release_dir):
    config = Path(".dart_tool/package_config.json").resolve()
    lock = Path("pubspec.lock").read_text(encoding="utf-8")
    packages = {item["name"]: item for item in json.loads(config.read_text(encoding="utf-8"))["packages"]}
    if "fvp" in packages or re.search(r"^  fvp:", lock, re.M):
        raise SystemExit("Desktop still resolves fvp")
    output = {"LICENSE-DAViewer.txt": Path("LICENSE").read_bytes()}
    for name, version in (*DART_PACKAGES, PLATFORM_PLUGIN[platform]):
        output[f"LICENSE-{name}.txt"] = flutter_license(name, version, packages, config, lock)
    if platform == "windows":
        output["LICENSE-Microsoft-WebView2-SDK.txt"] = nuget_notice(
            WEBVIEW_SDK, WEBVIEW_VERSION, release_dir / "WebView2Loader.dll"
        )
        output["LICENSE-Microsoft-WIL.txt"] = nuget_notice(WIL_SDK, WIL_VERSION)
    return output


def verify(zip_path, platform, expected, release_dir):
    if platform == "windows":
        required = ("daviewer.exe", "flutter_inappwebview_windows_plugin.dll", "WebView2Loader.dll")
    else:
        required = ("DAViewer.app/Contents/Info.plist",)
    with zipfile.ZipFile(zip_path) as archive:
        entries = {}
        for item in archive.infolist():
            name = item.filename
            key = name.casefold()
            if key in entries:
                raise SystemExit(f"Duplicate desktop ZIP member: {name}")
            entries[key] = item
            for component in PurePosixPath(name.replace(chr(92), "/")).parts:
                if OLD_PAYLOAD.match(component) or component.casefold() in EMBEDDED_ENGINE:
                    raise SystemExit(f"Unexpected bundled codec or WebView2 runtime: {name}")
        for name in required:
            entry = entries.get(name.casefold())
            if not entry or not entry.file_size:
                raise SystemExit(f"Missing desktop app/WebView file: {name}")
        for name, data in expected.items():
            entry = entries.get(name.casefold())
            if not entry or archive.read(entry) != data:
                raise SystemExit(f"Wrong or missing bundled notice: {name}")
        if platform == "windows":
            if archive.read(entries["webview2loader.dll"]) != (release_dir / "WebView2Loader.dll").read_bytes():
                raise SystemExit("Archived WebView2Loader.dll differs from the verified x64 loader")
        print(f"{platform} desktop archive: OS WebView; {len(expected)} exact license notices; no legacy codec payload")


def main():
    action, platform, release_dir, *archive = sys.argv[1:]
    if action not in {"stage", "verify"} or platform not in PLATFORM_PLUGIN or len(archive) != (action == "verify"):
        raise SystemExit("usage: desktop-webview-package.py {stage|verify} {windows|macos} RELEASE_DIR [ZIP]")
    release_dir = Path(release_dir)
    expected = names_and_notices(platform, release_dir)
    if action == "stage":
        notice_dir = release_dir / "ThirdPartyNotices"
        notice_dir.mkdir(exist_ok=False)
        for name, data in expected.items():
            if not data.strip():
                raise SystemExit(f"Empty copyright notice: {name}")
            (notice_dir / name).write_bytes(data)
    else:
        verify(Path(archive[0]), platform, {"ThirdPartyNotices/" + name: data for name, data in expected.items()}, release_dir)


if __name__ == "__main__":
    main()
