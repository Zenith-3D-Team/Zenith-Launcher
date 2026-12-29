"""The launcher with a real Zenith and a real Factorio, on this computer (Windows). Zenith opens on the screen.

  python launcher/tools/trial.py --zip <Zenith-0.3.3-...-windows.zip> --out <dir> [--packaged] [--old <zip of an older version>]
                                 [--other <folder of another version>]

launcher/app/tests/trial.gd does what a player would, about 10 minutes long: install from the zip (served by this script
on 127.0.0.1, nothing is downloaded), settings, add-ons, model packs, a new world, playing it again while Zenith starts
itself again, one of Factorio's saves, a safe start. Pictures and every log go to --out. With --old, that version is
installed first and then updated. With --packaged it is the launcher as a player gets it, a program exported just as
package_launcher.py does, only with the trial in it; without, the sources run in Godot's editor.

Nothing of the player's is used: APPDATA, LOCALAPPDATA and ProgramData are a new folder for every program started here,
so Zenith's and Factorio's user folders are in it too. The player's own are compared before and after. It doesn't start
while a Zenith or Factorio runs, while tests are locked on this PC (exit code 75) or while another test has the window
lock. It needs Godot 4.8 ($GODOT, else as tools/check.py finds it), a Factorio install and Pillow for the pictures.
"""

from __future__ import annotations

import argparse
import ctypes
import hashlib
import http.server
import importlib.util
import json
import os
import pathlib
import re
import shutil
import site
import subprocess
import sys
import tempfile
import threading
import time
import zipfile
import zlib
from ctypes import wintypes

LAUNCHER = pathlib.Path(__file__).resolve().parents[1]
ROOT = LAUNCHER.parent
MAX_SECONDS = 40 * 60
SPEED = 150e6  # bytes a second, so that there is time to cancel the download

sys.path.insert(0, str(ROOT / "tools"))  # its check.py, not the one beside this

import belt_truth_run  # noqa: E402
import check  # noqa: E402
import safe_delete  # noqa: E402


# --- Zenith's window (trial.gd calls these through --helper) ----------------------------------------------------------

def image_of(pid: int) -> str:
    k = ctypes.windll.kernel32
    k.OpenProcess.restype = wintypes.HANDLE
    h = k.OpenProcess(0x1000, False, pid)  # PROCESS_QUERY_LIMITED_INFORMATION
    if not h:
        return ""
    size = wintypes.DWORD(1024)
    text = ctypes.create_unicode_buffer(1024)
    ok = k.QueryFullProcessImageNameW(wintypes.HANDLE(h), 0, text, ctypes.byref(size))
    k.CloseHandle(wintypes.HANDLE(h))
    return text.value if ok else ""


def under(path: str, folder: str) -> bool:
    a, b = (os.path.normcase(os.path.realpath(p)) for p in (path, folder))
    return a.startswith(b + os.sep)


def window_of(pid: int) -> int:
    """Its largest visible window."""
    u = ctypes.windll.user32
    found: list[tuple[int, int]] = []

    @ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)
    def each(hwnd, _l):
        owner = wintypes.DWORD()
        u.GetWindowThreadProcessId(hwnd, ctypes.byref(owner))
        if owner.value == pid and u.IsWindowVisible(hwnd):
            r = wintypes.RECT()
            u.GetClientRect(hwnd, ctypes.byref(r))
            found.append((r.right * r.bottom, hwnd))
        return True

    u.EnumWindows(each, 0)
    return max(found)[1] if found else 0


def picture(hwnd: int, file: str) -> None:
    """Of the window itself, never of the screen: what else is open stays out of it."""
    from PIL import Image

    u, g = ctypes.windll.user32, ctypes.windll.gdi32
    for f in (u.GetDC, g.CreateCompatibleDC, g.CreateCompatibleBitmap, g.SelectObject):
        f.restype = ctypes.c_void_p
    r = wintypes.RECT()
    u.GetClientRect(wintypes.HWND(hwnd), ctypes.byref(r))
    w, h = r.right, r.bottom
    screen = ctypes.c_void_p(u.GetDC(None))
    dc = ctypes.c_void_p(g.CreateCompatibleDC(screen))
    bitmap = ctypes.c_void_p(g.CreateCompatibleBitmap(screen, w, h))
    g.SelectObject(dc, bitmap)
    done = u.PrintWindow(wintypes.HWND(hwnd), dc, 3)  # PW_CLIENTONLY | PW_RENDERFULLCONTENT
    head = (ctypes.c_uint32 * 10)(40, w, ctypes.c_uint32(-h).value, 1 | (32 << 16), 0, 0, 0, 0, 0, 0)
    data = ctypes.create_string_buffer(w * h * 4)
    g.GetDIBits(dc, bitmap, 0, h, data, head, 0)
    g.DeleteObject(bitmap)
    g.DeleteDC(dc)
    u.ReleaseDC(None, screen)
    if not done:
        raise SystemExit("PrintWindow failed")
    image = Image.frombuffer("RGB", (w, h), data, "raw", "BGRX", 0, 1)
    image.save(file)
    if len(image.resize((64, 36)).getcolors(64 * 36)) < 8:
        raise SystemExit(f"the picture is empty ({w}x{h})")
    print(f"{w}x{h}")


def ending(pid: int, file: pathlib.Path) -> int:
    """Waits for the program's end and writes its exit code. The launcher can't know that of a Zenith that started itself
    again: only who holds the process open while it ends can ask."""
    k = ctypes.windll.kernel32
    k.OpenProcess.restype = wintypes.HANDLE
    h = wintypes.HANDLE(k.OpenProcess(0x1000 | 0x100000, False, pid))  # and SYNCHRONIZE
    file.write_text("waiting", encoding="ascii")
    code = wintypes.DWORD()
    ended = bool(h) and k.WaitForSingleObject(h, 120_000) == 0 and k.GetExitCodeProcess(h, ctypes.byref(code))
    file.write_text(str(code.value) if ended else "unknown", encoding="ascii")
    return 0


def helper(root: str, what: str, pid: int, rest: list[str]) -> int:
    if not under(image_of(pid), root):
        raise SystemExit(f"process {pid} isn't a program of this trial")
    if what == "ending":
        return ending(pid, pathlib.Path(rest[0]))
    ctypes.windll.user32.SetProcessDPIAware()
    hwnd = window_of(pid)
    if not hwnd:
        raise SystemExit(f"process {pid} has no window")
    if what == "close":
        return 0 if ctypes.windll.user32.PostMessageW(wintypes.HWND(hwnd), 0x0010, 0, 0) else 1  # WM_CLOSE
    picture(hwnd, rest[0])
    return 0


# --- the download, on this computer -----------------------------------------------------------------------------------

def serve(files: dict[str, pathlib.Path]) -> tuple[http.server.ThreadingHTTPServer, list[str]]:
    asked: list[str] = []

    class One(http.server.BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"

        def do_GET(self) -> None:
            zip_file = files.get(self.path)
            if zip_file is None:
                self.send_error(404)
                return
            size = zip_file.stat().st_size
            asked.append("%s %s" % (self.headers.get("Range", "all"), self.headers.get("User-Agent", "")))
            m = re.fullmatch(r"bytes=(\d+)-(\d+)", self.headers.get("Range", ""))
            first, last = (int(m[1]), min(int(m[2]), size - 1)) if m else (0, size - 1)
            self.send_response(206 if m else 200)
            self.send_header("Content-Length", str(last - first + 1))
            if m:
                self.send_header("Content-Range", f"bytes {first}-{last}/{size}")
            self.end_headers()
            left = last - first + 1
            try:
                with zip_file.open("rb") as f:
                    f.seek(first)
                    while left > 0:
                        block = f.read(min(1 << 20, left))
                        self.wfile.write(block)
                        left -= len(block)
                        time.sleep(len(block) / SPEED)
            except OSError:
                pass  # cancelled

        def log_message(self, *_args) -> None:
            pass

    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), One)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server, asked


# --- the player's own files -------------------------------------------------------------------------------------------

def players_files() -> dict[str, tuple[int, int]]:
    """Size and time of what the launcher, Zenith or Factorio would write if a folder weren't the trial's own."""
    roaming, local, shared = (pathlib.Path(os.environ[n]) for n in ("APPDATA", "LOCALAPPDATA", "ProgramData"))
    zenith = roaming / "Godot/app_userdata/Zenith"
    out = {}
    for place, pattern in [(zenith, "*"), (zenith / "saves", "*"), (zenith / "addons", "*"), (zenith / "server-data", "*"),
                           (roaming / "Godot/app_userdata/Zenith Launcher", "**/*"), (local / "Zenith", "*"), (local / "Zenith/versions", "*"),
                           (shared / "Zenith", "*"), (roaming / "Factorio", "*"), (roaming / "Factorio/config", "*"),
                           (roaming / "Factorio/mods", "*"), (roaming / "Factorio/saves", "*")]:
        for f in place.glob(pattern) if place.is_dir() else []:
            if f.is_file() and f.name != ".recovery_mode_lock":  # that lock, of any editor that works on the launcher
                s = f.stat()
                out[str(f)] = (s.st_size, s.st_mtime_ns)
    return out


# --- the run ----------------------------------------------------------------------------------------------------------

def processes() -> list[dict]:
    """Every Zenith and Factorio that runs: {pid, name, path, line}. The player's own launcher may stay open."""
    ask = ("Get-CimInstance Win32_Process -Filter \"(Name like 'Zenith%' and not Name like 'Zenith-Launcher%') or Name='factorio.exe'\" | "
           "Select-Object ProcessId,Name,ExecutablePath,CommandLine | ConvertTo-Json -Compress")
    said = subprocess.run(["powershell", "-NoProfile", "-NonInteractive", "-Command", ask], capture_output=True, text=True,
                          creationflags=subprocess.CREATE_NO_WINDOW).stdout.strip()
    found = json.loads(said) if said else []
    return [{"pid": p["ProcessId"], "name": p["Name"], "path": p["ExecutablePath"] or "", "line": p["CommandLine"] or ""}
            for p in (found if isinstance(found, list) else [found])]


def leftovers(root: pathlib.Path) -> list[dict]:
    """Every Zenith and Factorio that this trial started."""
    return [p for p in processes() if under(p["path"], str(root)) or root.name in p["line"]]


def end_all(some: list[dict]) -> None:
    for p in some:
        subprocess.run(["taskkill", "/F", "/PID", str(p["pid"])], capture_output=True, creationflags=subprocess.CREATE_NO_WINDOW)


def installed_right(zip_file: pathlib.Path, folder: pathlib.Path) -> list[str]:
    """The files that aren't as they are in the zip."""
    wrong = []
    with zipfile.ZipFile(zip_file) as z:
        for i in z.infolist():
            if i.is_dir():
                continue
            f = folder / i.filename.split("/", 1)[1]
            crc = 0
            if f.is_file() and f.stat().st_size == i.file_size:
                with f.open("rb") as r:
                    while block := r.read(1 << 22):
                        crc = zlib.crc32(block, crc)
            if crc != i.CRC:
                wrong.append(i.filename)
    return wrong


def packaged(godot: str, work: pathlib.Path) -> str:
    """The launcher's program with the trial as its first scene."""
    app = work / "app"
    shutil.copytree(LAUNCHER / "app", app)
    for file, old, new in (("export_presets.cfg", 'exclude_filter="tests/*"', 'exclude_filter=""'),
                           ("project.godot", 'run/main_scene="res://scenes/main.tscn"', 'run/main_scene="res://tests/trial.tscn"')):
        text = (app / file).read_text(encoding="utf-8")
        if old not in text:
            raise SystemExit(f"{file} has no {old}")
        (app / file).write_text(text.replace(old, new), encoding="utf-8", newline="\n")
    program = work / "program/Zenith-Launcher.exe"
    program.parent.mkdir()
    r = subprocess.run([godot, "--headless", "--audio-driver", "Dummy", "--path", str(app), "--log-file", str(work / "export.log"),
                        "--export-release", "Windows", str(program)], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                       text=True, encoding="utf-8", errors="replace", timeout=600, creationflags=subprocess.CREATE_NO_WINDOW)
    if r.returncode != 0 or not program.is_file():
        raise SystemExit("the export failed\n" + r.stdout[-2500:])
    return str(program)


def take_screen(file: pathlib.Path, holder: int) -> tuple[belt_truth_run.WindowLock | None, str]:
    """The window lock when this trial made it, and why it can't start ("": it can). The lock of the process `holder`, the
    caller of a longer turn at the screen, is as good as its own and is left to it; one whose process is gone is removed."""
    said = file.read_text(encoding="utf-8", errors="replace") if file.is_file() else ""
    if holder > 0 and f" pid {holder} " in " ".join(["", *said.split(), ""]):
        return None, ""
    lock = belt_truth_run.WindowLock(file, "launcher trial", wait=0, poll=0.1)
    try:
        lock.acquire()
    except SystemExit as e:
        return None, str(e)
    return lock, ""


def own_folders(root: pathlib.Path) -> dict[str, str]:
    """The environment of everything started here: new user folders. Python's packages stay where they are: those that are
    installed for the user alone are looked for in APPDATA."""
    env = {k: v for k, v in os.environ.items() if k.upper() not in ("APPDATA", "LOCALAPPDATA", "PROGRAMDATA")}
    for name, folder in (("APPDATA", "a"), ("LOCALAPPDATA", "l"), ("ProgramData", "p")):
        (root / folder).mkdir()
        env[name] = str(root / folder)
    env["PYTHONUSERBASE"] = site.getuserbase()
    return env


def main() -> int:
    if len(sys.argv) > 4 and sys.argv[1] == "--helper":
        return helper(sys.argv[2], sys.argv[3], int(sys.argv[4]), sys.argv[5:])
    ap = argparse.ArgumentParser(description="The launcher with a real Zenith and Factorio.")
    ap.add_argument("--zip", type=pathlib.Path, required=True, help="a Zenith 0.3.3 download for Windows")
    ap.add_argument("--out", type=pathlib.Path, required=True, help="where the pictures and logs go")
    ap.add_argument("--other", type=pathlib.Path, help="a folder with another Zenith version: added to the list and taken off it")
    ap.add_argument("--old", type=pathlib.Path, help="an older Zenith download: installed first, then updated to --zip")
    ap.add_argument("--packaged", action="store_true", help="the exported program in place of the sources")
    ap.add_argument("--no-game", action="store_true", help="without a window: all but the steps that start Zenith, and no pictures")
    ap.add_argument("--dry-run", action="store_true", help="look whether it could start, and stop")
    ap.add_argument("--lock-of", type=int, default=0, metavar="PID", help="the window lock is held by this process for the trial: go on, and leave it")
    args = ap.parse_args()

    main_checkout = check.main_checkout()
    lock_file = main_checkout / "art-src/check-logs/TEST-LOCK.json"
    if lock_file.is_file() and json.loads(lock_file.read_text(encoding="utf-8-sig")).get("on"):
        print("BLOCKED: tests are locked on this PC")
        return 75
    window_lock = main_checkout / "art-src/alt/runs/window.lock"
    exe = check.godot_path()
    if exe is None or not args.zip.is_file() or (args.old and not args.old.is_file()):
        print("Godot 4.8 or a zip wasn't found")
        return 1
    if not args.no_game and importlib.util.find_spec("PIL") is None:
        print(f"Pillow, which the pictures need, isn't installed: {sys.executable} -m pip install pillow")
        return 1
    there = [] if args.no_game else processes()
    if there:
        print("BLOCKED: running already: " + ", ".join(f"{p['name']} ({p['pid']})" for p in there))
        return 1
    lock, other = (None, "") if args.no_game else take_screen(window_lock, args.lock_of)
    if other:
        print(f"BLOCKED: {other}")
        return 1
    try:
        return trial(args, exe)
    finally:  # whatever happened: nobody else can use the screen until then
        if lock:
            lock.release()


def trial(args: argparse.Namespace, exe: str) -> int:
    print(f"Godot: {exe}\nzip:   {args.zip} ({args.zip.stat().st_size / 1e6:.0f} MB)")
    if args.dry_run:
        print("nothing is in the way")
        return 0

    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=True)
    root = pathlib.Path(tempfile.mkdtemp(prefix="zl-"))  # short: Zenith's shader cache has long names
    build = root / "b"
    build.mkdir()
    # Before the player's files are looked at: Godot's editor keeps a lock in the launcher's user folder while it exports.
    program = [packaged(exe, build), "--audio-driver", "Dummy"] if args.packaged else [exe, "--audio-driver", "Dummy", "--path", str(LAUNCHER / "app")]
    before = players_files()
    failed = 0
    zips = {"": args.zip} | ({"old-": args.old} if args.old else {})
    server, asked = serve({f"/{which}Zenith.zip": f for which, f in zips.items()})
    try:
        env = own_folders(root)
        line = [*program, "--log-file", str(out / "launcher.log"), "--position", "-6000,-6000", *([] if args.packaged else ["res://tests/trial.tscn"]),
                "--", f"--trial-root={root.as_posix()}", f"--trial-out={out.as_posix()}", f"--trial-python={sys.executable}", f"--trial-tool={__file__}"]
        if args.no_game:
            line[len(program):len(program)] = ["--headless"]
            line.append("--trial-no-game")
        for which, file in zips.items():
            with file.open("rb") as f:
                sha = hashlib.file_digest(f, "sha256").hexdigest()
            line += [f"--trial-{which}size={file.stat().st_size}", f"--trial-{which}sha256={sha}",
                     f"--trial-{which}url=http://127.0.0.1:{server.server_address[1]}/{which}Zenith.zip",
                     f"--trial-{which}version={re.search(r'[0-9]+[.][0-9]+[.][0-9]+', file.name)[0]}"]
        if args.other:
            line.append(f"--trial-other={args.other.resolve().as_posix()}")
        # Normal priority: Zenith and Factorio inherit the launcher's, and a slowed down game proves nothing.
        run = subprocess.Popen(line, cwd=ROOT, env=env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                               text=True, encoding="utf-8", errors="replace", creationflags=subprocess.CREATE_NO_WINDOW)
        stop = threading.Timer(MAX_SECONDS, run.kill)
        stop.start()
        try:
            for said in run.stdout:
                print(said, end="", flush=True)
            failed += run.wait() != 0
        finally:  # stopped by hand too: the screen is given back only when nothing of the trial is left on it
            stop.cancel()
            if run.poll() is None:
                run.kill()
                run.wait()
                end_all(leftovers(root))
        if args.packaged:  # a program without a console says it only in its log
            print((out / "launcher.log").read_text(encoding="utf-8", errors="replace") if (out / "launcher.log").is_file() else "FAIL  it left no log")

        time.sleep(3)
        left = leftovers(root)
        if left:
            failed += 1
            print("FAIL  still running after the trial, ended now: " + ", ".join(f"{p['name']} ({p['pid']})" for p in left))
            end_all(left)
        versions = root / "l/Zenith/versions"
        for folder in versions.iterdir() if versions.is_dir() else []:
            wrong = installed_right(next((f for f in zips.values() if folder.name in f.name), args.zip), folder)
            failed += bool(wrong)
            print(f"{'FAIL' if wrong else 'ok'}    every file of {folder.name} is as in the zip" + (": " + ", ".join(wrong[:8]) if wrong else ""))
        print(f"      the launcher asked {len(asked)} times for pieces, as " + ", ".join(sorted({a.split(' ', 1)[1] for a in asked})))
        after = players_files()
        changed = sorted(f for f in {*before, *after} if before.get(f) != after.get(f))
        failed += bool(changed)
        print(f"{'FAIL' if changed else 'ok'}    none of the player's own {len(before)} files changed" + (": " + ", ".join(changed[:8]) if changed else ""))
    finally:
        server.shutdown()
        server.server_close()
    if failed:
        print(f"kept for looking at: {root}")
    else:
        safe_delete.remove_tree(root)
    print("the trial " + ("failed" if failed else "passed"))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
