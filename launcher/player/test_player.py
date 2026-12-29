"""The video player itself, bin/Zenith-Launcher-Player.exe, with Windows' WebView2: that it always ends, takes its browser with
it and leaves nothing behind. Its window is in one that is never shown, and it has no way to the internet, so nobody is asked
for a video. check.py runs it where the program and WebView2 are there.

  python launcher/player/test_player.py            about 30 s
"""

from __future__ import annotations

import contextlib
import ctypes
import json
import os
import pathlib
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from ctypes import wintypes

PLAYER = pathlib.Path(__file__).resolve().parent / "bin/Zenith-Launcher-Player.exe"
VIDEO = "aaaaaaaaaaa"
NOWHERE = {"WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS": "--proxy-server=127.0.0.1:9"}
HIDDEN = getattr(subprocess, "CREATE_NO_WINDOW", 0)


def has_webview2() -> bool:
    import winreg

    for root, way in ((winreg.HKEY_LOCAL_MACHINE, "SOFTWARE\\WOW6432Node\\"), (winreg.HKEY_LOCAL_MACHINE, "SOFTWARE\\"), (winreg.HKEY_CURRENT_USER, "Software\\")):
        try:
            with winreg.OpenKey(root, way + "Microsoft\\EdgeUpdate\\Clients\\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}") as key:
                if winreg.QueryValueEx(key, "pv")[0] not in ("", "0.0.0.0"):
                    return True
        except OSError:
            pass
    return False


class Window:
    """Stands in for the launcher's."""

    def __init__(self) -> None:
        self.user = ctypes.WinDLL("user32")
        self.user.CreateWindowExW.restype = wintypes.HWND
        self.user.CreateWindowExW.argtypes = [wintypes.DWORD, wintypes.LPCWSTR, wintypes.LPCWSTR, wintypes.DWORD, *[ctypes.c_int] * 4,
                                              wintypes.HWND, wintypes.HMENU, wintypes.HINSTANCE, wintypes.LPVOID]
        self.user.DestroyWindow.argtypes = self.user.IsWindowVisible.argtypes = [wintypes.HWND]
        self.handle = self.user.CreateWindowExW(0, "Static", "never shown", 0x00CF0000, 0, 0, 900, 600, None, None, None, None)

    def live(self, seconds: float, until=lambda: False) -> bool:
        """Lets its messages through; whether `until` came true."""
        m, end = wintypes.MSG(), time.monotonic() + seconds
        while time.monotonic() < end:
            while self.user.PeekMessageW(ctypes.byref(m), None, 0, 0, 1):
                self.user.DispatchMessageW(ctypes.byref(m))
            if until():
                return True
            time.sleep(0.01)
        return until()


class Run:
    def __init__(self, test: unittest.TestCase, window: Window, env: dict[str, str], video: str = VIDEO, *more: str) -> None:
        self.window = window
        folder = tempfile.TemporaryDirectory(prefix="zl-player-", ignore_cleanup_errors=True)
        test.addCleanup(folder.cleanup)
        self.cache = pathlib.Path(folder.name)
        self.said: list[str] = []
        self.program = subprocess.Popen([str(PLAYER), f"--window={window.handle}", f"--video={video}", f"--cache={self.cache}", "--place=0,0,640,360",
                                         "--muted", *more], stdin=subprocess.PIPE, stdout=subprocess.PIPE, env={**os.environ, **env})
        test.addCleanup(self.over)
        self.reader = threading.Thread(target=lambda: self.said.extend(line.decode().strip() for line in self.program.stdout), daemon=True)
        self.reader.start()

    def over(self) -> None:
        if self.program.poll() is None:
            self.program.kill()
        self.program.wait()
        with contextlib.suppress(OSError):  # it was over before it was told something
            self.program.stdin.close()
        self.reader.join(5)
        self.program.stdout.close()

    def tell(self, line: str) -> None:
        with contextlib.suppress(OSError):  # it may have ended by itself: there is no internet
            self.program.stdin.write((line + "\n").encode())
            self.program.stdin.flush()

    def ended(self, seconds: float = 75.0) -> bool:  # the longest it gives itself, on a very busy computer; else about one
        return self.window.live(seconds, lambda: self.program.poll() is not None)

    def left(self) -> list[str]:
        return [str(f.relative_to(self.cache)) for f in self.cache.rglob("*")][:5]

    def browsers(self) -> int:
        """Browser processes that have this run's folder."""
        ask = "Get-CimInstance Win32_Process -Filter \"Name='msedgewebview2.exe'\" | Select-Object -ExpandProperty CommandLine | ConvertTo-Json -Compress"
        said = subprocess.run(["powershell", "-NoProfile", "-NonInteractive", "-Command", ask], capture_output=True, text=True, creationflags=HIDDEN).stdout
        lines = json.loads(said) if said.strip() else []
        return sum(self.cache.name in (one or "") for one in (lines if isinstance(lines, list) else [lines]))


class Player(unittest.TestCase):
    def setUp(self) -> None:
        self.window = Window()
        self.addCleanup(lambda: self.window.user.DestroyWindow(self.window.handle))

    def test_closed_at_any_moment(self) -> None:
        """It always goes, and its folder with it: before the browser is there, while it starts, and after."""
        for at in (0.0, 0.05, 0.15, 0.25, 0.35, 0.5, 0.8):
            run = Run(self, self.window, NOWHERE)
            self.window.live(at)
            run.tell("stop")
            self.assertTrue(run.ended(), f"closed at {at} s it doesn't end")
            self.assertEqual(run.left(), [], f"closed at {at} s it leaves something (exit code {run.program.returncode})")
        end = time.monotonic() + 30  # the browser's helpers go a moment after it
        while (still := run.browsers()) and time.monotonic() < end:
            self.window.live(0.5)
        self.assertEqual(still, 0, "a part of its browser stays")
        self.assertFalse(self.window.user.IsWindowVisible(self.window.handle))

    def test_ended_by_force(self) -> None:
        """The launcher ends one that doesn't go within half a second of "stop" (player_program.gd end_all()), and one that hangs:
        its browser goes with it, the launcher's window isn't held back, and the next one empties its folder."""
        runs = []
        for at, hangs in ((0.05, False), (0.15, False), (0.3, False), (0.5, False), (0.8, False), (0.2, True), (0.5, True), (0.8, True)):
            other = Window()
            run = Run(self, other, NOWHERE)
            other.live(at)
            if hangs:  # every thread of it
                ctypes.WinDLL("ntdll").NtSuspendProcess(wintypes.HANDLE(int(run.program._handle)))
            run.tell("stop")
            other.live(0.5)
            run.program.kill()
            from_ = time.monotonic()
            other.user.DestroyWindow(other.handle)
            self.assertLess(time.monotonic() - from_, 1.0, f"ended after {at} s it holds the launcher's window back")
            runs.append((at, hangs, run))
        kept = [run for _at, _hangs, run in runs if any(run.cache.glob("youtube-player/*/EBWebView"))]
        self.assertGreater(len(kept), 0, "none had a browser: this test shows nothing")
        end = time.monotonic() + 30
        while (still := [(at, hangs) for at, hangs, run in runs if run.browsers()]) and time.monotonic() < end:
            self.window.live(0.5)
        self.assertEqual(still, [], "its browser stays")
        print(f"\nended by force: {len(kept)} of {len(runs)} had a browser, all gone {time.monotonic() - from_:.1f} s after the last")
        cache = kept[-1].cache
        again = subprocess.Popen([str(PLAYER), f"--window={self.window.handle}", f"--video={VIDEO}", f"--cache={cache}", "--place=0,0,640,360", "--muted"],
                                 stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, env={**os.environ, **NOWHERE})
        again.stdin.write(b"stop\n")
        again.stdin.close()
        self.assertTrue(self.window.live(75, lambda: again.poll() is not None))
        self.assertEqual(kept[-1].left(), [], "the next one leaves its folder")

    def test_no_internet(self) -> None:
        run = Run(self, self.window, NOWHERE, VIDEO, "--quiet")
        self.assertTrue(run.ended())
        run.over()
        self.assertEqual((run.said, run.left()), (["failed network"], []))

    def test_no_webview2(self) -> None:
        with tempfile.TemporaryDirectory(prefix="zl-player-none-") as none:
            run = Run(self, self.window, {"WEBVIEW2_BROWSER_EXECUTABLE_FOLDER": none})
            self.assertTrue(run.ended())
            run.over()
        self.assertEqual((run.said, run.left()), (["failed no-runtime"], []))

    def test_the_launcher_is_gone(self) -> None:
        run = Run(self, self.window, NOWHERE)
        self.window.live(0.2)
        run.program.stdin.close()
        self.assertTrue(run.ended(), "its input is closed")
        self.assertEqual(run.left(), [])
        other = Window()
        run = Run(self, other, NOWHERE)
        other.live(0.2)
        other.user.DestroyWindow(other.handle)
        self.assertTrue(run.ended(), "the launcher's window is gone")
        self.assertEqual(run.left(), [])

    def test_what_it_was_given(self) -> None:
        for video in ("", "aaaaaaaaaa", "../aaaaaaaa", "aaaaa&aaaaa", '"><script>a'):
            run = Run(self, self.window, NOWHERE, video)
            self.assertTrue(run.ended())
            run.over()
            self.assertEqual((run.said, run.program.returncode, run.left()), (["failed start"], 2, []), video)

    def test_only_its_own_folders_are_emptied(self) -> None:
        """What a run that was ended by force left goes with the next; a link in it goes, what it leads to stays."""
        run = Run(self, self.window, NOWHERE)
        run.tell("stop")
        self.assertTrue(run.ended())
        mine, theirs = run.cache / "youtube-player", run.cache / "theirs"
        theirs.mkdir()
        (theirs / "kept.txt").write_text("kept")
        (mine / "4294967294/EBWebView").mkdir(parents=True)
        (mine / "4294967294/EBWebView/old").write_text("old")
        (mine / "not a number").mkdir()
        for link in (mine / "4294967290", mine / "4294967294/link"):
            subprocess.run(["cmd", "/c", "mklink", "/J", str(link), str(theirs)], check=True, capture_output=True, creationflags=HIDDEN)
        again = subprocess.Popen([str(PLAYER), f"--window={self.window.handle}", f"--video={VIDEO}", f"--cache={run.cache}", "--place=0,0,640,360", "--muted"],
                                 stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, env={**os.environ, **NOWHERE})
        again.stdin.write(b"stop\n")
        again.stdin.close()
        self.assertTrue(self.window.live(75, lambda: again.poll() is not None))
        self.assertEqual(sorted(f.name for f in mine.iterdir()), ["not a number"])
        self.assertEqual((theirs / "kept.txt").read_text(), "kept")


if __name__ == "__main__":
    if os.name != "nt" or not PLAYER.is_file() or not has_webview2():
        print("NOT RUN: it needs Windows, WebView2 and a built player")
        sys.exit(0)
    unittest.main()
