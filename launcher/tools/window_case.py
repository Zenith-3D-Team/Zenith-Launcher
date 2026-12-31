"""One case in real windows (Windows): a save of Factorio's is started from the launcher, changed and saved in Zenith with
"Back up and save", started from the launcher again, and opened by Factorio alone.

  python launcher/tools/window_case.py --zenith <folder of a built Zenith that plays in place> --out <folder>
         [--launcher <folder of the launcher's sources>] [--checks <tools folder with saves_in_place_check.py>]
         [--factorio <factorio.exe>] [--minutes 8] [--idle 120] [--lock-of <pid>]

The launcher runs from its sources, in a copy, beside the screen; Zenith's window is the only one on it, 1600x900, muted.
Buttons are pressed by events the two programs give their own windows (launcher/app/tests/window_case.gd, and the add-on in
window_case_driver/), never by the computer's mouse. Playing in place, which the launcher has switched off, is switched on
by that test scene for itself, only inside this test's own folders; result.json says so.

Everything is made up and lies in a folder of its own in TEMP: APPDATA, LOCALAPPDATA and ProgramData of every program
started here, the saves, the settings. Nothing of the player's is read or written. Ports from 48200.

Exit codes: 0 every point was checked in real windows and is right; 1 one of them isn't (or it took too long); 2 the test
itself couldn't be made, so it says nothing; 75 not run: something is missing, the tests are locked, another test has the
screen, or somebody is at the PC. The last line says it in a sentence. Whatever happens, only what was started here is ended.
"""

from __future__ import annotations

import argparse
import ctypes
import importlib.util
import json
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import threading
import time
from ctypes import wintypes

sys.dont_write_bytecode = True
HERE = pathlib.Path(__file__).resolve().parent
LAUNCHER = HERE.parent
ROOT = LAUNCHER.parent
sys.path.insert(0, str(HERE))

import trial  # noqa: E402  (puts the repository's tools on the path)

OK, FAILED, INVALID, NOT_RUN = 0, 1, 2, 75
TOUCHED = "stopped: somebody is at the PC"
WORLD = "Window case"
PORT = 48200
COAL, GEARS = 11, 23
SETTINGS = [["graphics", "window_mode", "windowed"], ["graphics", "resolution", "1600x900"], ["graphics", "fps_cap", 60], ["sound", "master", 0.0]]
#: Every one of these has to be found right, or the case hasn't passed.
POINTS = {
    "windows": "the launcher and Zenith have real windows",
    "folders": "both programs use only the test's own folders",
    "listed": "the Worlds page shows Factorio's save, to be played in place",
    "started": "Play on the Worlds page starts Zenith with the save itself",
    "untouched": "the save stays as it is while it is played",
    "asked": "Save game asks before it writes",
    "saved": "Back up and save writes the world back into the save",
    "backup": "the untouched save lies in save-backups, byte for byte",
    "quit": "Zenith quits by its own menu, with exit code 0",
    "shown": "the launcher shows the save as it is now",
    "again": "played again from the launcher, the change is there",
    "alone": "Factorio without the bridge opens the save, with the change in it",
    "player": "the player has their own character there, with everything they had",
    "kept": "nothing wrote to the save after that",
    "clean": "nothing was written into Zenith's folder, and nothing the test started still runs",
}


class Stop(Exception):
    """The end of it, with the exit code and the sentence."""

    def __init__(self, code: int, why: str):
        super().__init__(why)
        self.code, self.why = code, why


# --- what is started, and who else is there ---------------------------------------------------------------------------

class Job:
    """A Windows job: every program started here and everything those start. It ends with this process, however that ends."""

    def __init__(self) -> None:
        class Basic(ctypes.Structure):
            _fields_ = [("a", ctypes.c_int64 * 2), ("flags", wintypes.DWORD), ("b", ctypes.c_size_t * 2), ("c", wintypes.DWORD), ("d", ctypes.c_size_t), ("e", wintypes.DWORD * 2)]

        class Extended(ctypes.Structure):
            _fields_ = [("basic", Basic), ("io", ctypes.c_uint64 * 6), ("memory", ctypes.c_size_t * 4)]

        self.k = ctypes.WinDLL("kernel32", use_last_error=True)
        self.k.CreateJobObjectW.restype = self.k.OpenProcess.restype = wintypes.HANDLE
        self.handle = wintypes.HANDLE(self.k.CreateJobObjectW(None, None))
        limits = Extended()
        limits.basic.flags = 0x2000  # KILL_ON_JOB_CLOSE
        if not self.k.SetInformationJobObject(self.handle, 9, ctypes.byref(limits), ctypes.sizeof(limits)):
            raise OSError(ctypes.get_last_error(), "no job object")

    def add(self, program: subprocess.Popen) -> None:
        if not self.k.AssignProcessToJobObject(self.handle, wintypes.HANDLE(int(program._handle))) and program.poll() is None:
            program.kill()
            raise OSError(ctypes.get_last_error(), "a program couldn't be put into the job")

    def has(self, pid: int) -> bool:
        h = wintypes.HANDLE(self.k.OpenProcess(0x1000, False, pid))
        there = wintypes.BOOL()
        ok = bool(h) and self.k.IsProcessInJob(h, self.handle, ctypes.byref(there))
        if h:
            self.k.CloseHandle(h)
        return bool(ok and there)

    def running(self) -> int:
        counts = (ctypes.c_uint32 * 12)()  # JOBOBJECT_BASIC_ACCOUNTING_INFORMATION: ActiveProcesses is its tenth number
        self.k.QueryInformationJobObject(self.handle, 1, ctypes.byref(counts), 48, None)
        return counts[10]

    def end(self) -> None:
        self.k.TerminateJobObject(self.handle, 1)


def last_touch() -> int:
    """When mouse or keyboard were last used, in Windows' own milliseconds. Events a program gives itself don't count."""
    class Info(ctypes.Structure):
        _fields_ = [("size", wintypes.UINT), ("time", wintypes.DWORD)]

    info = Info(ctypes.sizeof(Info), 0)
    ctypes.windll.user32.GetLastInputInfo(ctypes.byref(info))
    return info.time


def idle_seconds() -> float:
    return ((ctypes.windll.kernel32.GetTickCount() - last_touch()) & 0xFFFFFFFF) / 1000.0


def callers() -> list[int]:
    """The processes this one was started by, nearest first."""
    class Entry(ctypes.Structure):
        _fields_ = [("size", wintypes.DWORD), ("usage", wintypes.DWORD), ("pid", wintypes.DWORD), ("heap", ctypes.c_size_t), ("module", wintypes.DWORD),
                    ("threads", wintypes.DWORD), ("parent", wintypes.DWORD), ("priority", ctypes.c_long), ("flags", wintypes.DWORD), ("name", wintypes.WCHAR * 260)]

    k = ctypes.WinDLL("kernel32")
    k.CreateToolhelp32Snapshot.restype = wintypes.HANDLE
    all_of_them = wintypes.HANDLE(k.CreateToolhelp32Snapshot(2, 0))
    entry, parent = Entry(ctypes.sizeof(Entry)), {}
    more = k.Process32FirstW(all_of_them, ctypes.byref(entry))
    while more:
        parent[entry.pid] = entry.parent
        more = k.Process32NextW(all_of_them, ctypes.byref(entry))
    k.CloseHandle(all_of_them)
    out, pid = [], parent.get(os.getpid(), 0)
    while pid and pid not in out:
        out.append(pid)
        pid = parent.get(pid, 0)
    return out


def holder(lock: pathlib.Path) -> int:
    """Who holds the window lock when it is one of the callers (the night's run, for its own commands), else 0."""
    said = lock.read_text(encoding="utf-8", errors="replace").split() if lock.is_file() else []
    return next((pid for pid in callers() if str(pid) in said), 0)


class Watch(threading.Thread):
    """Ends everything when somebody touches the PC or the time is up. Whoever waits in the main thread hears of it at the next
    check(); if that doesn't come, `last` is called and the process ends all the same."""

    def __init__(self, job, seconds: float, last, touch=last_touch, step=0.5, grace=10.0, leave=os._exit) -> None:
        super().__init__(daemon=True)
        self.job, self.end_at, self.last, self.touch, self.step, self.grace, self.leave = job, time.monotonic() + seconds, last, touch, step, grace, leave
        self.seconds, self.first, self.why, self.done = seconds, touch(), None, threading.Event()

    def run(self) -> None:
        while not self.done.wait(self.step):
            if self.touch() != self.first:
                self.why = Stop(NOT_RUN, TOUCHED)
            elif time.monotonic() > self.end_at:
                self.why = Stop(FAILED, f"failed: it wasn't done after {self.seconds / 60:.0f} minutes")
            if self.why:
                self.job.end()
                if not self.done.wait(self.grace):
                    self.last(self.why)
                    self.leave(self.why.code)
                return

    def check(self) -> None:
        if self.why:
            raise self.why


# --- the two programs -------------------------------------------------------------------------------------------------

class Driver:
    """Commands for a program, as files in a folder (window_case.gd, window_case_driver/main.gd)."""

    def __init__(self, name: str, folder: pathlib.Path, watch: Watch, alive) -> None:
        self.name, self.dir, self.watch, self.alive, self.n = name, folder, watch, alive, 0
        folder.mkdir(parents=True)

    def do(self, *command, seconds=60.0):
        self.n += 1
        part = self.dir / f"{self.n}.new"
        part.write_text(json.dumps(command), encoding="utf-8")
        part.rename(self.dir / f"{self.n}.do")
        done, end = self.dir / f"{self.n}.done", time.monotonic() + seconds
        while True:
            self.watch.check()
            try:
                return json.loads(done.read_text(encoding="utf-8"))
            except (FileNotFoundError, PermissionError):  # (not yet, or just renamed)
                pass
            if not self.alive():
                raise Stop(FAILED, f"failed: {self.name} ended by itself")
            if time.monotonic() > end:
                raise Stop(FAILED, f"failed: {self.name} gave no answer to \"{command[0]}\" for {seconds:.0f} s")
            time.sleep(0.05)


class Process:
    """A program somebody else started, held open so that its exit code can be read."""

    def __init__(self, pid: int) -> None:
        self.pid, self.k = pid, ctypes.windll.kernel32
        self.k.OpenProcess.restype = wintypes.HANDLE
        self.handle = wintypes.HANDLE(self.k.OpenProcess(0x1000 | 0x100000, False, pid))

    def ended(self) -> bool:
        return not self.handle or self.k.WaitForSingleObject(self.handle, 0) == 0

    def code(self) -> int:
        code = wintypes.DWORD(1)
        self.k.GetExitCodeProcess(self.handle, ctypes.byref(code))
        return code.value


def on_screen(pid: int) -> tuple[int, str]:
    """The program's window, and what is wrong with it as a window somebody could use ("": nothing)."""
    u = ctypes.windll.user32
    hwnd = trial.window_of(pid)
    if not hwnd:
        return 0, "it has no visible window"
    r = wintypes.RECT()
    u.GetWindowRect(wintypes.HWND(hwnd), ctypes.byref(r))
    if u.IsIconic(wintypes.HWND(hwnd)) or r.right <= 0 or r.bottom <= 0 or r.left >= u.GetSystemMetrics(0) or r.top >= u.GetSystemMetrics(1):
        return hwnd, "its window isn't on the screen"
    if r.right - r.left > 1940 or r.bottom - r.top > 1120:
        return hwnd, f"its window is too large ({r.right - r.left}x{r.bottom - r.top})"
    return hwnd, ""


# --- the case ---------------------------------------------------------------------------------------------------------

class Case:
    def __init__(self, args: argparse.Namespace, tools, factorio: pathlib.Path, godot: str) -> None:
        self.args, self.tools, self.factorio, self.godot = args, tools, factorio, godot
        self.out: pathlib.Path = args.out
        self.points: dict[str, dict] = {}
        self.started = time.time()
        self.root = pathlib.Path(tempfile.mkdtemp(prefix="wc-")).resolve()
        self.written = False

    # results

    def point(self, name: str, ok: bool, detail: str = "", go_on=True) -> bool:
        assert name in POINTS
        old = self.points.get(name, {"ok": True, "detail": ""})
        self.points[name] = {"ok": old["ok"] and bool(ok), "detail": "; ".join(x for x in (old["detail"], "" if ok else detail) if x)}
        self.say(f"{'ok  ' if ok else 'FAIL'}  {POINTS[name]}" + (f": {detail}" if detail and not ok else ""))
        if not ok and not go_on:
            raise Stop(FAILED, f"failed: {POINTS[name]}: no, {detail}")
        return bool(ok)

    def say(self, text: str) -> None:
        print(f"{time.time() - self.started:5.0f} s  {text}", flush=True)

    def verdict(self) -> Stop:
        wrong = [n for n in POINTS if not self.points.get(n, {}).get("ok", False)]
        if not wrong:
            return Stop(OK, f"passed: a Factorio save was played in place from the launcher and is right in Factorio alone ({len(POINTS)} points, in real windows)")
        first = wrong[0]
        said = self.points[first]["detail"] if first in self.points else "it was never looked at"
        return Stop(FAILED, f"failed: not shown that {POINTS[first]}: {said}" + (f" (and {len(wrong) - 1} more)" if len(wrong) > 1 else ""))

    def write(self, end: Stop) -> None:
        if self.written:
            return
        self.written = True
        (self.out / "result.json").write_text(json.dumps({
            "exit_code": end.code, "result": end.why, "seconds": round(time.time() - self.started), "zenith": str(self.args.zenith),
            "in_place": "switched on by the test for itself; the launcher as it is delivered has it off",
            "points": {n: {"what": POINTS[n], "checked": n in self.points, **self.points.get(n, {"ok": False, "detail": ""})} for n in POINTS}},
            indent=1, ensure_ascii=False), encoding="utf-8")

    # steps

    def run(self, watch: Watch, job: Job) -> None:
        self.watch, self.job = watch, job
        self.prepare()
        self.open_launcher()
        self.first_time()
        self.second_time()
        self.launcher.do("quit")
        self.wait(lambda: self.program.poll() is not None, 20, "the launcher didn't close", "clean")
        self.alone()
        self.job_empty()

    def wait(self, until, seconds: float, why: str, name: str):
        """What `until` says once that isn't nothing; else the point `name` has failed."""
        end = time.monotonic() + seconds
        while True:
            self.watch.check()
            got = until()
            if got:
                return got
            if time.monotonic() > end:
                self.point(name, False, why, go_on=False)
            time.sleep(0.2)

    def prepare(self) -> None:
        self.env = trial.own_folders(self.root)
        self.env["HOME"] = self.env["USERPROFILE"] = str(self.root)
        self.env.pop("ZENITH_NO_FACTORIO", None)
        (self.root / "window-case").write_text("the test's own folder", encoding="ascii")
        app = self.root / "app"
        shutil.copytree(self.args.launcher / "app", app)
        window = app / "scripts/core/one_window.gd"  # its port range is another test's in the night
        text = window.read_text(encoding="utf-8")
        if "const PORTS := 41000" not in text:
            raise Stop(INVALID, "invalid: the launcher's own port isn't where this case moves it from")
        window.write_text(text.replace("const PORTS := 41000", f"const PORTS := {PORT + 200}"), encoding="utf-8", newline="\n")
        if not (app / ".godot/global_script_class_cache.cfg").is_file():
            subprocess.run([self.godot, "--headless", "--audio-driver", "Dummy", "--path", str(app), "--log-file", str(self.out / "import.log"), "--import"],
                           env=self.env, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, creationflags=subprocess.CREATE_NO_WINDOW, timeout=150)
        shutil.copytree(HERE / "window_case_driver", self.root / "driver")
        self.of_zenith = self.look(self.args.zenith)
        self.user = self.root / "a/Godot/app_userdata/Zenith"
        mods = self.user / "server-data/mods"
        mods.mkdir(parents=True)  # the made-up world is without the expansion
        mods.joinpath("mod-list.json").write_text(json.dumps({"mods": [{"name": n, "enabled": n in ("base", "factorio-3d-bridge")}
            for n in ("base", "factorio-3d-bridge", "space-age", "quality", "elevated-rails", "recycler")]}), encoding="utf-8")
        self.save = self.root / f"a/Factorio/saves/{WORLD}.zip"
        self.save.parent.mkdir(parents=True)
        self.say("a world is made by Factorio alone")
        try:
            shutil.copyfile(self.tools.make_plain(self.factorio, self.root / "make", PORT + 90), self.save)
            self.reader = self.tools.Factorio(self.factorio, self.root / "alone", PORT + 95)
            self.before = self.reader.read(self.save, "before")
        except (self.tools.Failed, subprocess.TimeoutExpired, OSError) as e:
            self.watch.check()
            raise Stop(INVALID, "invalid: the test's own world couldn't be made: " + " ".join(str(e).split())[:300]) from e
        self.first = self.save.read_bytes()
        os.utime(self.save, (time.time() - 86400,) * 2)  # yesterday's: what the launcher shows has to change
        self.stamp = int(self.save.stat().st_mtime)

    @staticmethod
    def look(folder: pathlib.Path) -> dict[str, tuple[int, int]]:
        return {f.relative_to(folder).as_posix(): (s.st_size, s.st_mtime_ns) for f in folder.rglob("*") if f.is_file() and (s := f.stat())}

    def open_launcher(self) -> None:
        (self.root / "launcher.cfg").write_text('[network]\n\nmode="manual"\n', encoding="utf-8")
        r = self.root.as_posix()
        line = [self.godot, "--audio-driver", "Dummy", "--path", str(self.root / "app"), "--log-file", str(self.out / "launcher.log"), "--position", "-6000,-6000",
                "res://tests/window_case.tscn", "--", "--offline", f"--case-root={r}", f"--case-drive={r}/drive-launcher", f"--config={r}/launcher.cfg",
                f"--cache-dir={r}/cache", f"--library-dir={r}/versions", f"--pictures-dir={r}/pictures"]
        self.launcher = Driver("the launcher", self.root / "drive-launcher", self.watch, lambda: self.program.poll() is None)
        self.program = subprocess.Popen(line, cwd=self.root, env=self.env, stdin=subprocess.DEVNULL, stdout=(self.out / "launcher.txt").open("wb"),
                                        stderr=subprocess.STDOUT, creationflags=subprocess.CREATE_NO_WINDOW)
        self.facts = self.launcher.do("facts", seconds=90)
        self.wait(lambda: self.facts["display"] != "headless" and trial.window_of(self.facts["pid"]), 15, f"the launcher has no window: {self.facts}", "windows")
        self.point("folders", all(self.mine(self.facts[k]) for k in ("user", "zenith_user", "saves")), f"the launcher uses {self.facts}", go_on=False)
        options = f"--mute \"--addons={r}/driver\" \"--drive={r}/drive-zenith\" --port-base={PORT} --update-check=off --addon-recommend=off"
        no = self.launcher.do("prepare", self.args.zenith.as_posix(), [*SETTINGS, ["factorio", "executable", self.factorio.as_posix()]], options)
        if no:
            raise Stop(INVALID, f"invalid: the launcher can't use this Zenith: {no}")
        self.zenith = Driver("Zenith", self.root / "drive-zenith", self.watch, lambda: self.launcher_says("running"))
        if not self.launcher_says("in_place"):
            raise Stop(NOT_RUN, "not run: this Zenith can't play a save in place")

    def mine(self, path: str) -> bool:
        return trial.under(path, str(self.root))

    def launcher_says(self, what: str):
        self.asked_at = getattr(self, "asked_at", 0.0)
        if what == "running" and time.monotonic() - self.asked_at < 2.0:
            return True  # (asked twice a second it would only slow the launcher down)
        self.asked_at = time.monotonic()
        return self.launcher.do("game")[what]

    def shot(self, name: str, pid: int = 0) -> None:
        """A picture of the launcher or, with its process, of Zenith's window: an empty one is no window."""
        file = self.out / f"{name}.png"
        if not pid:
            self.point("windows", self.launcher.do("shot", file.as_posix()) and file.is_file(), f"no picture of the launcher ({name})", go_on=False)
            return
        hwnd, wrong = on_screen(pid)
        try:
            if not wrong:
                trial.picture(hwnd, str(file))
        except SystemExit as e:
            wrong = str(e)
        self.watch.check()
        self.point("windows", not wrong, f"Zenith at \"{name}\": {wrong}", go_on=False)

    def press(self, name: str, button: str, inside: str) -> None:
        """A click on Zenith's button; the window it is in may just be opening."""
        said, end = "", time.monotonic() + 15
        while time.monotonic() < end:
            said = self.zenith.do("click", button, inside)
            if not said:
                return
            time.sleep(0.3)
        self.point(name, False, said, go_on=False)

    def play(self, name: str) -> Process:
        self.launcher.do("open", "worlds")
        shown = self.wait(lambda: (w := self.launcher.do("worlds"))["chosen"] and w, 30, "the Worlds page shows no save", "listed")
        there = [s for s in shown["saves"] if os.path.normcase(os.path.realpath(s["path"])) == os.path.normcase(os.path.realpath(self.save))]
        right = len(shown["saves"]) == 1 and len(there) == 1 and there[0]["in_place"] and WORLD in shown["words"]
        self.point("listed", right, f"it shows {shown['saves']}", go_on=False)
        self.shot(f"{name}-launcher")
        said = self.launcher.do("click", "Play", "worlds")
        self.point(name, said == "", said, go_on=False)
        self.say("Zenith starts")
        state = self.wait(lambda: (s := self.zenith.do("state", seconds=200))["state"] != "BUSY" and s["state"] != "CONNECTING"
                          and (s["state"] == "PLAYING" or s["top"]) and s, 200, "Zenith didn't come into the world", name)
        self.point(name, state["state"] == "PLAYING", f"Zenith says {state['words']}", go_on=False)
        same = os.path.normcase(os.path.realpath(state["world"])) == os.path.normcase(os.path.realpath(self.save))
        self.point(name, same and pathlib.Path(state["working"]) != self.save, f"Zenith plays {state['world']}", go_on=False)
        self.point("folders", self.mine(state["user"]) and self.mine(state["working"]) and self.job.has(state["pid"]), f"Zenith uses {state['user']}", go_on=False)
        self.point("windows", state["display"] != "headless", "Zenith runs without a window", go_on=False)
        self.zenith.do("rcon", "/sc rcon.print(1)")  # (Factorio holds back a save's first Lua command)
        time.sleep(3)
        self.shot(f"{name}-zenith", state["pid"])
        return Process(state["pid"])

    def lua(self, code: str) -> str:
        return self.zenith.do("rcon", "/sc __factorio-3d-bridge__ " + " ".join(code.split())).strip()

    def menu(self, name: str) -> None:
        for _ in range(4):  # Esc first closes what is open over the game
            self.zenith.do("escape")
            time.sleep(0.4)
            if self.zenith.do("state")["menu"]:
                return
        self.point(name, False, "Esc doesn't open the game's menu", go_on=False)

    def quit(self, name: str, zenith: Process) -> None:
        self.menu(name)
        self.press(name, "Exit", "EscMenu")
        self.press(name, "QuitGame", "ExitChoice")
        end = time.monotonic() + 60
        while not zenith.ended():  # it may ask once more: what was played since is not to be saved
            self.watch.check()
            if time.monotonic() > end:
                self.point(name, False, "Zenith didn't quit", go_on=False)
            if self.launcher.do("game")["running"] and self.zenith_asks(zenith):
                self.shot(f"{name}-asks-on-leaving", zenith.pid)
                self.press(name, "DontSave", self.asks)
                end = time.monotonic() + 60
            time.sleep(0.3)
        self.point("quit", zenith.code() == 0, f"exit code {zenith.code()}")
        self.wait(lambda: not self.launcher.do("game")["running"], 30, "the launcher still says that Zenith runs", "shown")

    def zenith_asks(self, zenith: Process) -> bool:
        """Whether its window with the question is open; no when it is on its way out."""
        self.zenith.alive, was = (lambda: not zenith.ended()), self.zenith.alive
        try:
            self.asks = self.zenith.do("state", seconds=45)["top"]
            return self.asks in ("Overwrite", "AskSave")
        except Stop:
            self.watch.check()
            if zenith.ended():
                return False
            raise
        finally:
            self.zenith.alive = was

    def first_time(self) -> None:
        zenith = self.play("started")
        said = self.lua(f"""local c = storage.f3d.puppet local n = c.insert{{name="coal", count={COAL}}}
            local at = c.surface.find_non_colliding_position("wooden-chest", {{c.position.x + 3, c.position.y}}, 30, 1)
            local k = c.surface.create_entity{{name="wooden-chest", position=at, force="player"}}
            rcon.print(n .. " " .. k.insert{{name="iron-gear-wheel", count={GEARS}}})""")
        if said != f"{COAL} {GEARS}":
            raise Stop(INVALID, f"invalid: the world couldn't be changed: {said[:200]}")
        self.say(f"changed in Zenith: {COAL} coal for the character, a chest with {GEARS} gear wheels")
        time.sleep(2)
        self.shot("changed-zenith", zenith.pid)
        self.point("untouched", self.save.read_bytes() == self.first, "it was written to", go_on=False)
        self.menu("asked")
        self.shot("menu-zenith", zenith.pid)
        self.press("asked", "SaveGame", "EscMenu")
        state = self.wait(lambda: (s := self.zenith.do("state"))["top"] and s, 60, "no question came", "asked")
        self.shot("question-zenith", zenith.pid)
        self.point("asked", state["top"] == "Overwrite" and self.save.read_bytes() == self.first, f"{state['top']}: {state['words']}", go_on=False)
        self.press("saved", "backup", "Overwrite")
        state = self.wait(lambda: not (s := self.zenith.do("state"))["saving"] and (s["said"] or s["top"]) and s, 90, "Zenith isn't done with saving", "saved")
        self.shot("saved-zenith", zenith.pid)
        self.now = self.save.read_bytes()
        self.point("saved", state["said"].startswith("Saved") and self.now != self.first, state["said"] or state["words"], go_on=False)
        kept = [f for f in (self.user / "save-backups").rglob("*.zip")]
        self.point("backup", any(f.read_bytes() == self.first for f in kept), f"there are {[f.name for f in kept]}")
        self.quit("quit", zenith)

    def second_time(self) -> None:
        self.point("kept", self.save.read_bytes() == self.now, "quitting wrote to it")
        self.launcher.do("open", "play")
        self.launcher.do("open", "worlds")
        stamp = int(self.save.stat().st_mtime)
        shown = self.wait(lambda: (w := self.launcher.do("worlds"))["saves"] and w["saves"][0]["modified"] == stamp and w, 30, "it still shows the old one", "shown")
        self.point("shown", stamp > self.stamp and shown["saves"][0]["size"] == len(self.now) and "Today" in shown["words"], shown["words"][:300])
        self.shot("shown-launcher")
        zenith = self.play("again")
        said = self.lua("""local c = storage.f3d.puppet local n = 0
            for _, k in pairs(c.surface.find_entities_filtered{name="wooden-chest"}) do n = n + k.get_item_count("iron-gear-wheel") end
            rcon.print(c.get_item_count("coal") .. " " .. n)""")
        want = f"{self.coal(self.before) + COAL} {GEARS}"
        self.point("again", said == want, f"coal and gear wheels: {said[:100]} instead of {want}")
        self.quit("again", zenith)

    @staticmethod
    def coal(world: dict) -> int:
        return world["players"][0]["items"].get("main:coal", 0)

    def alone(self) -> None:
        self.point("kept", self.save.read_bytes() == self.now, "playing it again and quitting without saving wrote to it")
        self.say("Factorio alone opens the save")
        try:
            after = self.reader.read(self.save, "after")
            copy = self.root / "alone/copy.zip"
            shutil.copyfile(self.save, copy)
            self.reader.start(copy)
            self.reader.lua("rcon.print(1)")
            gears = self.reader.lua('local n = 0 for _, k in pairs(game.surfaces[1].find_entities_filtered{name="wooden-chest"}) do n = n + k.get_item_count("iron-gear-wheel") end rcon.print(n)').strip()
        except (self.tools.Failed, subprocess.TimeoutExpired) as e:
            self.watch.check()
            self.point("alone", False, " ".join(str(e).split())[:300], go_on=False)
        finally:
            self.reader.kill()
        (self.out / "factorio-alone.json").write_text(json.dumps({"before": self.before, "after": after, "gears": gears}, indent=1), encoding="utf-8")
        self.point("alone", "factorio-3d-bridge" not in after["mods"], "the bridge was there too")
        self.point("alone", self.coal(after) == self.coal(self.before) + COAL and gears == str(GEARS), f"{self.coal(after)} coal, {gears} gear wheels")
        was, now = self.before["players"][0], after["players"][0]
        self.point("player", len(after["players"]) == 1 and now["controller"] == "character" and len(after["characters"]) == 1 and after["characters"][0]["owned"],
                   f"{now['controller']}, {len(after['characters'])} characters")
        want = {**was["items"], "main:coal": self.coal(self.before) + COAL}
        self.point("player", now["items"] == want, f"{now['items']} instead of {want}")
        self.point("kept", self.save.read_bytes() == self.now, "looking at it wrote to it")

    def job_empty(self) -> None:
        end = time.monotonic() + 15
        while self.job.running() and time.monotonic() < end:
            self.watch.check()
            time.sleep(0.2)
        self.point("clean", self.job.running() == 0, f"{self.job.running()} programs still run")
        now = self.look(self.args.zenith)
        changed = sorted(f for f in {*now, *self.of_zenith} if now.get(f) != self.of_zenith.get(f))
        self.point("clean", not changed, f"changed in Zenith's folder: {changed[:5]}")

    def tidy(self, passed: bool) -> None:
        """The programs' own logs go to --out; the folder goes, or stays to be looked at."""
        user = self.root / "a/Godot/app_userdata/Zenith"
        for f in [*user.glob("logs/*.log"), user / "server-data/factorio-current.log"]:
            if f.is_file():
                shutil.copyfile(f, self.out / f"zenith-{f.name}")
        if passed:
            trial.safe_delete.remove_tree(self.root)
        else:
            print(f"kept for looking at: {self.root}")


def in_job(job: Job, watch: Watch):
    """subprocess.Popen for the whole of this process, the tools it uses too: nothing is started past the job."""
    class Inside(subprocess.Popen):
        def __init__(self, *args, **how) -> None:
            watch.check()
            super().__init__(*args, **how)
            job.add(self)

    return Inside


def load(file: pathlib.Path):
    spec = importlib.util.spec_from_file_location("saves_in_place_check", file)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def ready(args: argparse.Namespace) -> tuple[object, pathlib.Path, str]:
    """All that is needed, or Stop(NOT_RUN)."""
    def no(why: str):
        raise Stop(NOT_RUN, "not run: " + why)

    if os.name != "nt":
        no("this case is for Windows")
    lock = trial.check.main_checkout() / "art-src/check-logs/TEST-LOCK.json"
    if lock.is_file() and json.loads(lock.read_text(encoding="utf-8-sig")).get("on"):
        no("tests are locked on this PC")
    if not (args.zenith / "Zenith.exe").is_file():
        no("there is no Zenith.exe in the folder given with --zenith")
    if not (args.launcher / "app/project.godot").is_file():
        no("--launcher needs the folder of the launcher's sources: a packaged one holds no test and has playing in place off")
    if not (args.launcher / "app/tests/window_case.tscn").is_file():
        no("these sources of the launcher don't have this case")
    checks = args.checks / "saves_in_place_check.py"
    if not checks.is_file():
        no("saves_in_place_check.py isn't there: give its folder with --checks")
    if importlib.util.find_spec("PIL") is None:
        no("Pillow, which the pictures need, isn't installed")
    godot = trial.check.godot_path()
    if godot is None:
        no("Godot 4.8 wasn't found")
    tools = load(checks)
    factorio = tools.scratch_server.find_factorio(args.factorio)
    if factorio is None:
        no("Factorio wasn't found")
    if there := [p for p in trial.processes() if trial.window_of(p["pid"])]:  # (one without a window is in nobody's way)
        no("running already: " + ", ".join(f"{p['name']} ({p['pid']})" for p in there))
    if idle_seconds() < args.idle:
        raise Stop(NOT_RUN, TOUCHED)
    return tools, factorio, godot


def main() -> int:
    for stream in (sys.stdout, sys.stderr):
        stream.reconfigure(encoding="utf-8", errors="replace")
    ap = argparse.ArgumentParser(description="A Factorio save played in place from the launcher, in real windows.")
    ap.add_argument("--zenith", type=pathlib.Path, required=True, help="the folder of a built Zenith that can play in place")
    ap.add_argument("--out", type=pathlib.Path, required=True, help="where the pictures, logs and result.json go")
    ap.add_argument("--launcher", type=pathlib.Path, default=LAUNCHER, help="the launcher's sources (default: these)")
    ap.add_argument("--checks", type=pathlib.Path, default=ROOT / "tools", help="the folder with saves_in_place_check.py")
    ap.add_argument("--factorio", help="factorio.exe (found by itself otherwise)")
    ap.add_argument("--minutes", type=float, default=8.0)
    ap.add_argument("--idle", type=float, default=120.0, help="seconds nobody must have touched the PC before it starts")
    ap.add_argument("--lock-of", type=int, default=0, metavar="PID", help="the window lock is held by this process for it: go on, and leave it")
    args = ap.parse_args()
    args.zenith, args.launcher, args.checks, args.out = (p.resolve() for p in (args.zenith, args.launcher, args.checks, args.out))
    args.out.mkdir(parents=True, exist_ok=True)
    (args.out / "result.json").unlink(missing_ok=True)  # one of an earlier run
    end = only(args)
    if not (args.out / "result.json").is_file():
        (args.out / "result.json").write_text(json.dumps({"exit_code": end.code, "result": end.why, "points": {}}, indent=1), encoding="utf-8")
    print(end.why, flush=True)
    return end.code


def only(args: argparse.Namespace) -> Stop:
    """The case with the screen to itself: how it ended."""
    lock = None
    try:
        tools, factorio, godot = ready(args)
        file = trial.check.main_checkout() / "art-src/alt/runs/window.lock"
        lock, other = trial.take_screen(file, args.lock_of or holder(file))
        if other:
            return Stop(NOT_RUN, "not run: another test has the screen: " + " ".join(other.split())[:200])
        ctypes.windll.user32.SetProcessDPIAware()
        return play(Case(args, tools, factorio, godot), Job(), args.minutes * 60)
    except Stop as e:
        return e
    finally:
        if lock:
            lock.release()


def play(case, job, seconds: float, **watching) -> Stop:
    """Runs the case under the watch. Whatever it ends with, what was started is ended and the result written."""
    def last(why: Stop) -> None:
        case.write(why)
        print(why.why, flush=True)

    watch = Watch(job, seconds, last, **watching)
    real = subprocess.Popen
    subprocess.Popen = in_job(job, watch)
    watch.start()
    try:
        case.run(watch, job)
        watch.check()
        end = case.verdict()
    except Stop as e:
        end = e
    except KeyboardInterrupt:
        end = Stop(NOT_RUN, "stopped by hand")
    except Exception as e:  # noqa: BLE001  (a fault of the test is no proof of anything)
        end = Stop(INVALID, f"invalid: the test itself failed: {type(e).__name__}: {' '.join(str(e).split())[:300]}")
    finally:
        job.end()
        watch.done.set()
        subprocess.Popen = real
    end = watch.why or end  # what failed because everything was ended says nothing
    watch.join(2)
    case.write(end)
    try:
        case.tidy(end.code == OK)
    except OSError as e:
        print(f"      its folder couldn't be removed: {e}")
    return end


if __name__ == "__main__":
    sys.exit(main())
