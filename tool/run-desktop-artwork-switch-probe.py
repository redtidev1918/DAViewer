#!/usr/bin/env python3
"""Isolated repeat playback against synthetic, silent loopback files."""
import ctypes
import json
import os
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
from threading import Thread
import time


def close_windows_window(pid):
    from ctypes import wintypes
    user = ctypes.windll.user32
    handles = []
    callback_type = ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)

    @callback_type
    def collect(hwnd, _):
        owner = wintypes.DWORD()
        user.GetWindowThreadProcessId(hwnd, ctypes.byref(owner))
        if owner.value == pid and user.IsWindowVisible(hwnd):
            handles.append(hwnd)
        return True
    user.EnumWindows(collect, 0)
    if not handles:
        raise RuntimeError('Could not find the test app window for WM_CLOSE')
    if not user.PostMessageW(handles[0], 0x0010, 0, 0):
        raise RuntimeError('Could not normally close the test app window')


def main():
    win = os.environ['RUNNER_OS'] == 'Windows'
    built = Path('build/windows/x64/runner/Release' if win else
                 'build/macos/Build/Products/Release/DAViewer.app')
    with tempfile.TemporaryDirectory(prefix='daviewer-switch-') as d:
        root = Path(d)
        unpacked = root / 'unpacked'
        shutil.copytree(built, unpacked, symlinks=not win)
        executable = unpacked / ('daviewer.exe' if win else 'Contents/MacOS/DAViewer')
        assert executable.is_file(), executable
        forbidden = re.compile(r'(?:^|[/_.-])(?:lib)?(?:fvp|mdk|ffmpeg|ass|dav1d|braw|r3d)(?=$|[/_.-])', re.I)
        assert not [p for p in unpacked.rglob('*') if forbidden.search(str(p.relative_to(unpacked)))]
        fixtures = {}
        for ext, codec, mime in [('mp4', 'libx264', 'video/mp4'), ('webm', 'libvpx-vp9', 'video/webm')]:
            target = root / f'fixture.{ext}'
            command = ['ffmpeg', '-hide_banner', '-loglevel', 'error', '-f', 'lavfi',
                       '-i', 'testsrc2=size=160x90:rate=24', '-t', '3', '-an',
                       '-c:v', codec, '-pix_fmt', 'yuv420p']
            if ext == 'mp4':
                command += ['-movflags', '+faststart']
            subprocess.run(command + [str(target)], check=True)
            fixtures[f'/fixture.{ext}'] = mime, target.read_bytes()

        class Handler(BaseHTTPRequestHandler):
            def do_HEAD(self):
                self.send_file(False)

            def do_GET(self):
                self.send_file(True)

            def send_file(self, send_data):
                if self.path not in fixtures:
                    self.send_error(404)
                    return
                mime, data = fixtures[self.path]
                start, end = 0, len(data)-1
                req = self.headers.get('Range')
                if req:
                    m = re.fullmatch(r'bytes=(\d+)-(\d*)', req)
                    if not m:
                        self.send_error(416)
                        return
                    start = int(m[1])
                    end = min(end, int(m[2])) if m[2] else end
                    if not 0 <= start <= end:
                        self.send_error(416)
                        return
                self.send_response(206 if req else 200)
                self.send_header('Content-Type', mime)
                self.send_header('Accept-Ranges', 'bytes')
                self.send_header('Content-Length', str(end-start+1))
                if req:
                    self.send_header('Content-Range', f'bytes {start}-{end}/{len(data)}')
                self.end_headers()
                if send_data:
                    try:
                        self.wfile.write(data[start:end+1])
                    except (BrokenPipeError, ConnectionResetError):
                        pass

        with ThreadingHTTPServer(('127.0.0.1', 0), Handler) as server:
            thread = Thread(target=server.serve_forever, daemon=True)
            thread.start()
            report = root / 'report.json'
            env = dict(os.environ, DA_SWITCH_REPORT=str(report),
                       DA_SWITCH_ORIGIN=f'http://localhost:{server.server_port}')
            try:
                with (root / 'app.log').open('wb') as log:
                    child = subprocess.Popen([str(executable)], cwd=executable.parent,
                                             env=env, stdout=log, stderr=subprocess.STDOUT)
                    try:
                        deadline = time.monotonic() + 220
                        result = None
                        while time.monotonic() < deadline:
                            if report.is_file():
                                try:
                                    result = json.loads(report.read_text(encoding='utf-8'))
                                    break
                                except json.JSONDecodeError:
                                    pass
                            if child.poll() is not None and not report.is_file():
                                break
                            time.sleep(.15)
                        print(json.dumps(result))
                        if not result or not result.get('passed') or len(result['cases']) != 24:
                            print((root / 'app.log').read_text(errors='replace')[-4500:])
                            raise RuntimeError('The real desktop widget did not finish all 24 route cycles')
                        if win:
                            close_windows_window(child.pid)
                        if child.wait(timeout=20) != 0:
                            raise RuntimeError('Application did not exit cleanly')
                    finally:
                        if child.poll() is None:
                            child.terminate()
                            child.wait(timeout=5)
            finally:
                server.shutdown()
                thread.join(timeout=5)


if __name__ == '__main__':
    main()
