"""The launcher's update of itself with real packed programs, from a server on this computer that plays GitHub.

    python launcher/tools/update_trial.py --out <folder>              builds two launchers and tries everything, without a window
    python launcher/tools/update_trial.py --out <folder> --old <zip>  the older one is this trial zip (of the last public version)
    python launcher/tools/update_trial.py --out <folder> --window     opens the older one in a window, to press the button oneself

The programs are trial builds (package_launcher.py --trial): only they read the override.cfg by which app/tests/update_trial.gd
gets in and presses the button. The one players get (--public <zip>, else built too) is started once with such a file: it must not
take it. The newer launcher is this working copy's with a higher version, or --new <zip>. Each case has a folder of its own with things of a
player's in it: an update that works, one cut off after every step, a new launcher that ends at once or can't start, a broken
download, files that are held, a folder that can't be written to. After each: a launcher starts, it is whole, and nothing of the
player's has changed.
"""
from __future__ import annotations

import argparse
import ctypes
import hashlib
import http.server
import json
import os
import pathlib
import re
import signal
import subprocess
import sys
import tempfile
import threading
import time
import zipfile
from unittest import mock

HERE = pathlib.Path(__file__).resolve().parent
sys.path[:0] = [str(HERE), str(HERE.parents[1] / "tools")]
import child_job  # noqa: E402
import package_launcher as package  # noqa: E402

LINUX = sys.platform.startswith("linux")
PLATFORM = "linux" if LINUX else "windows"
PROGRAM = package.PLATFORMS[PLATFORM][1]
DRIVER = HERE.parent / "app/tests/update_trial.gd"
STAGE, OLD = "Zenith-Launcher-update", "old-version"
MINE = {"my notes.txt": b"mine", "Save game.zip": b"a world", "pictures/one.png": b"a picture"}
BEFORE = ["prepared", "downloaded", "unpacked", "tried", "noted", "old file away", "files there", "program away"]  # the old one is what starts
AFTER = ["program there", "started", "said", "before clearing", "cleared"]


class Site(http.server.ThreadingHTTPServer):
    files: dict[str, bytes] = {}
    promised: dict[str, int] = {}  # sizes that are said, where less is sent


class Answer(http.server.BaseHTTPRequestHandler):
    def do_GET(self) -> None:
        path = self.path.split("?")[0]
        data = self.server.files.get(path)
        asked = re.match(r"bytes=(\d+)-", self.headers.get("Range", ""))
        start = int(asked[1]) if asked and data is not None else 0
        whole = self.server.promised.get(path, len(data or b""))
        self.send_response(404 if data is None else 206 if start else 200)
        if start:
            self.send_header("Content-Range", f"bytes {start}-{whole - 1}/{whole}")
        self.send_header("Content-Length", str(whole - start))
        self.end_headers()
        try:
            self.wfile.write((data or b"")[start:])
        except OSError:
            pass  # it has gone

    def log_message(self, *_args) -> None:
        pass


def version_of(zip_file: pathlib.Path) -> str:
    return re.fullmatch(rf"Zenith-Launcher-([\d.]+)-{PLATFORM}-trial\.zip", zip_file.name)[1]


def build(work: pathlib.Path, higher: int, platform: str = PLATFORM) -> pathlib.Path:
    out = package.trial(package.check.godot_path(), platform, work / "build", work / "zips", higher, with_player=package.PLAYER.is_file())
    print("built", out.name, flush=True)
    return out


def build_public(work: pathlib.Path) -> pathlib.Path:
    with tempfile.TemporaryDirectory(prefix="zenith-launcher-build-") as tmp, mock.patch.object(package, "OUT", work / "public"):
        return package.package(package.check.godot_path(), PLATFORM, pathlib.Path(tmp), with_player=package.PLAYER.is_file())


def published(zip_file: pathlib.Path) -> str:
    """The name launchers look for."""
    return zip_file.name.replace("-trial.zip", ".zip")


def broken_program(zip_file: pathlib.Path, to: pathlib.Path) -> bytes:
    """The same package with a program that can't start, and a list that says it is right."""
    with zipfile.ZipFile(zip_file) as z, zipfile.ZipFile(to, "w", zipfile.ZIP_DEFLATED) as out:
        for i in z.infolist():
            if not i.filename.endswith("/" + package.LIST):
                out.writestr(i, b"not a program" if i.filename.endswith("/" + PROGRAM) else z.read(i))
    said = package.file_list(to)
    with zipfile.ZipFile(to, "a", zipfile.ZIP_DEFLATED) as out:
        out.writestr(f"{published(to).rsplit('-', 1)[0]}/{package.LIST}", said)
    return to.read_bytes()


def seen(folder: pathlib.Path) -> dict[str, str]:
    return {p.relative_to(folder).as_posix(): hashlib.sha256(p.read_bytes()).hexdigest() if p.is_file() else "folder" for p in folder.rglob("*")}


def alive(pid: int) -> bool:
    if LINUX:
        try:
            return pathlib.Path(f"/proc/{pid}/stat").read_text().rsplit(")", 1)[1].split()[0] != "Z"
        except OSError:
            return False
    k = ctypes.WinDLL("kernel32")
    k.OpenProcess.restype = ctypes.c_void_p
    k.CloseHandle.argtypes = [ctypes.c_void_p]
    k.WaitForSingleObject.argtypes = [ctypes.c_void_p, ctypes.c_ulong]
    handle = k.OpenProcess(0x00100000, False, pid)
    if not handle:
        return False
    there = k.WaitForSingleObject(handle, 0) == 0x102
    k.CloseHandle(handle)
    return there


class Trial:
    def __init__(self, work: pathlib.Path, old: pathlib.Path, new: pathlib.Path, newest: pathlib.Path | None, public: pathlib.Path | None):
        self.work, self.old, self.new, self.newest, self.public = work, old, new, newest, public
        self.from_v, self.to_v = version_of(old), version_of(new)
        self.passed = self.failed = self.cases = 0
        self.site = Site(("127.0.0.1", 0), Answer)
        threading.Thread(target=self.site.serve_forever, daemon=True).start()
        self.page = f"http://127.0.0.1:{self.site.server_address[1]}/releases/"
        self.good = new.read_bytes()
        self.offer(self.good)

    def say(self, what: str, good: bool, detail: object = "") -> None:
        self.passed, self.failed = self.passed + bool(good), self.failed + (not good)
        print(("ok    " if good else "FAIL  ") + f"{self.name}: {what}" + ("" if good else f"   {detail}"), flush=True)

    def offer(self, data: bytes, sends: bytes | None = None) -> None:
        """A release with `data`; `sends`: what arrives in its place."""
        name, tag = published(self.new), "v" + self.to_v
        release = {"tag_name": tag, "html_url": self.page + "tag/" + tag, "body": "Something new", "draft": False, "prerelease": False, "assets": [
            {"name": name, "size": len(data), "digest": "sha256:" + hashlib.sha256(data).hexdigest(), "browser_download_url": f"{self.page}download/{tag}/{name}"}]}
        path = f"/releases/download/{tag}/{name}"
        self.site.files = {"/list": json.dumps([release]).encode(), path: data if sends is None else sends}
        self.site.promised = {path: len(data)}

    def folder(self, name: str, zip_file: pathlib.Path | None = None, at: str = "Mein Launcher ü (1)") -> pathlib.Path:
        self.name, self.runs, self.cases = name, 0, self.cases + 1
        self.case = self.work / "cases" / f"{self.cases:02}"
        self.home = self.case / at
        with zipfile.ZipFile(zip_file or self.old) as z:
            for i in z.infolist():
                to = self.home / i.filename.split("/", 1)[1]
                to.parent.mkdir(parents=True, exist_ok=True)
                to.write_bytes(z.read(i))
                to.chmod(i.external_attr >> 16 & 0o777)
        for n, data in MINE.items():
            (self.home / n).parent.mkdir(exist_ok=True)
            (self.home / n).write_bytes(data)
        (self.home / "override.cfg").write_text(f'[autoload]\n\nUpdateTrial="*{DRIVER.as_posix()}"\n', encoding="utf-8", newline="\n")
        (self.case / "launcher.cfg").write_text('[network]\n\nmode="manual"\n')  # else the first start's question is open, and a restart waits for it
        self.first = seen(self.home)
        return self.home

    def done(self) -> None:
        """The programs of a case that is through: over 300 MB."""
        for p in self.case.rglob("*"):
            if p.is_file() and p.stat().st_size > 1 << 20 and not p.is_symlink():
                p.unlink()

    def want(self, version: str) -> dict[str, str]:
        if version == self.from_v:
            return self.first
        with zipfile.ZipFile(self.new) as z:
            new = {i.filename.split("/", 1)[1]: hashlib.sha256(z.read(i)).hexdigest() for i in z.infolist()}
        return {k: v for k, v in self.first.items() if k in MINE or k in ("override.cfg", "pictures")} | new

    def line(self, exe: pathlib.Path, press: bool, kill: str, bad: str, window: bool) -> list[str]:
        self.said = self.case / f"said-{self.runs}.jsonl"
        plan = self.case / f"trial-{self.runs}.json"
        plan.write_text(json.dumps({"out": self.said.as_posix(), "url": self.page.replace("/releases/", "/list"), "page": self.page, "press": press, "kill": kill,
                                    "bad": bad, "keep_ms": 60000 if window else 500}), encoding="utf-8")
        c = self.case.as_posix()
        (self.case / "zenith").mkdir(exist_ok=True)
        return [str(exe), *([] if window else ["--headless", "--audio-driver", "Dummy"]), "--", f"--config={c}/launcher.cfg", f"--cache-dir={c}/cache", f"--zenith-user-dir={c}/zenith",
                f"--library-dir={c}/versions", f"--pictures-dir={c}/Pictures", "--one-window", f"--trial={plan.as_posix()}", "--page=settings"]

    def env(self) -> dict[str, str]:
        return {**os.environ, "APPDATA": str(self.case / "appdata"), "XDG_DATA_HOME": str(self.case / "appdata"), "XDG_CONFIG_HOME": str(self.case / "appdata")}

    def run(self, exe: pathlib.Path | None = None, press: bool = False, kill: str = "", bad: str = "", most: float = 150) -> list[dict]:
        """Starts a launcher as a player does, and waits until it and all it started have ended."""
        self.runs += 1
        line = self.line(exe or self.home / PROGRAM, press, kill, bad, False)
        with (self.case / f"out-{self.runs}.txt").open("wb") as out:
            first = subprocess.Popen(line, cwd=self.case, env=self.env(), stdout=out, stderr=out, stdin=subprocess.DEVNULL, creationflags=0 if LINUX else 0x08000000)
        until, quiet = time.monotonic() + most, 0
        while time.monotonic() < until:
            first.poll()
            quiet = 0 if any(alive(p) for p in {int(r["pid"]) for r in self.rows()} | {first.pid}) else quiet + 1
            if quiet >= 12:  # 3 s: one that was just started has said so by then
                return self.rows()
            time.sleep(0.25)
        for p in {int(r["pid"]) for r in self.rows()} | {first.pid}:  # (all started by this trial)
            if p > 0 and alive(p):
                os.kill(p, signal.SIGTERM)
        self.say("everything ended by itself", False, self.rows())
        return self.rows()

    def rows(self) -> list[dict]:
        return [json.loads(r) for r in self.said.read_text(encoding="utf-8").split("\n")[:-1]] if self.said.is_file() else []

    def whole(self, version: str, what: str) -> None:
        now, want = seen(self.home), self.want(version)
        self.say(f"{what}: launcher {version} is whole, the player's files are as they were, nothing is left over", now == want,
                 {k: (now.get(k, "")[:8], want.get(k, "")[:8]) for k in now.keys() | want.keys() if now.get(k) != want.get(k)})

    def starts(self, version: str, program: pathlib.Path | None = None) -> None:
        rows = self.run(program)
        self.say(f"started again it is {version}", [r["version"] for r in rows if r["what"] == "opened"] == [version] and rows[-1]["what"] == "ends", rows)
        self.whole(version, "after that")

    def stays(self, rows: list[dict], words: str, again: bool = True) -> None:
        last = next((r for r in rows if r["what"] == "stays"), {})
        self.say(f"it says why ({words})", words in last.get("error", "") and last.get("asks") is True and last.get("paused") is False, rows)
        self.whole(self.from_v, "it stays as it was")
        if again:
            self.starts(self.from_v)

    def not_all_back(self, name: str) -> None:
        """The new one ends at once, and `name` is held just when it should be put back."""
        home = self.folder(f"the new one ends at once and {name} is held")
        old, held, through = home / STAGE / OLD / name, [], threading.Event()

        def hold() -> None:
            while not through.wait(0.002):
                if old.is_file() and (home / name).is_file():
                    held.append((home / name).open("rb"))
                    return
        waits = threading.Thread(target=hold)
        waits.start()
        rows = self.run(press=True, bad=self.to_v)
        through.set()
        waits.join()
        error = next((r for r in rows if r["what"] == "stays"), {}).get("error", "")
        kept = old.is_file() and hashlib.sha256(old.read_bytes()).hexdigest() == self.first[name]
        if name == PROGRAM:
            self.say("it says where the old one is, and it is there", kept and old.as_posix() in error, rows)
        else:
            self.say("it says what isn't back, and that is kept", kept and "Not everything is back yet: " + name in error, rows)
        for f in held:
            f.close()
        self.starts(self.from_v, old if name == PROGRAM else None)
        self.done()

    def twice(self) -> None:
        """Two updates in a row in one folder, with a file of the player's in the update's own folder that keeps it there."""
        home = self.folder("two updates in a row")
        mine = home / STAGE / OLD / "mine too.txt"
        mine.parent.mkdir(parents=True)
        mine.write_text("mine")
        self.run(press=True)
        self.say("the first one leaves its folder", (home / STAGE / "started.txt").is_file())
        first = self.to_v, self.new
        self.to_v, self.new = version_of(self.newest), self.newest
        self.offer(self.newest.read_bytes())
        rows = self.run(press=True)
        now, want = seen(home), self.want(self.to_v)
        self.say(f"the second one opens and stays: launcher {self.to_v} is whole", [r["version"] for r in rows if r["what"] == "opened"] == [first[0], self.to_v] and
                 not any(r["what"] == "stays" for r in rows) and all(now.get(k) == v for k, v in want.items()) and mine.is_file(), rows)
        self.to_v, self.new = first
        self.offer(self.good)
        self.done()

    def closed(self) -> None:
        """What a file beside the program can change: nothing in the one players get, and in a trial build the version it says."""
        for zip_file, takes in ((self.public, False), (self.old, True)):
            home = self.folder(f"an override.cfg beside {zip_file.name}", zip_file)
            with (home / "override.cfg").open("a", encoding="utf-8") as f:
                f.write('\n[application]\n\nconfig/version="98.7.6"\n')
            self.runs, said = 1, self.case / "version.txt"
            line = [*self.line(home / PROGRAM, False, "", "", False), f"--update-check={said.as_posix()}", "--offline"]
            subprocess.run(line, cwd=self.case, env=self.env(), stdin=subprocess.DEVNULL, capture_output=True, timeout=120, creationflags=0 if LINUX else 0x08000000)
            version = said.read_text(encoding="utf-8").strip() if said.is_file() else "nothing"
            own = re.search(r"-([\d.]+)-", zip_file.name)[1]
            self.say("it reads it, as a trial build does" if takes else "it starts, and nothing of that file is read",
                     (version, bool(self.rows())) == ((("zenith-launcher 98.7.6"), True) if takes else ("zenith-launcher " + own, False)), (version, self.rows()))
            self.done()

    def no_rights(self) -> None:
        home = self.folder("a folder that can't be written to")
        everyone = "*S-1-1-0"
        subprocess.run(["chmod", "a-w", str(home)] if LINUX else ["icacls", str(home), "/deny", everyone + ":(WD,AD,DC)"], check=True, stdout=subprocess.DEVNULL)
        try:
            if LINUX and os.access(home, os.W_OK):
                print(f"NOT RUN  {self.name}: root writes everywhere; run the trial as another user", flush=True)
            else:
                self.stays(self.run(press=True), "can't write into its own folder", again=False)
        finally:
            subprocess.run(["chmod", "u+w", str(home)] if LINUX else ["icacls", str(home), "/remove:d", everyone], check=True, stdout=subprocess.DEVNULL)
        self.done()

    def all(self) -> None:
        if self.public:
            self.closed()
        self.folder("update")
        rows = self.run(press=True)
        opened = [r for r in rows if r["what"] == "opened"]
        self.say("the button says it", any(r["what"] == "asked" and r["button"] == "Update launcher" for r in rows), rows)
        self.say("the new one opens in the same place, on the same page, with the same folders",
                 [r["version"] for r in opened] == [self.from_v, self.to_v] and opened[0]["exe"] == opened[1]["exe"] and opened[1]["page"] == "settings"
                 and opened[0]["args"] == opened[1]["args"] and not any(r["what"] == "waits" for r in rows), rows)
        self.whole(self.to_v, "updated")
        self.starts(self.to_v)
        self.done()

        for at in ["Zenith-Launcher", f"Zenith-Launcher-{self.from_v}"]:  # the folders of the two downloads
            home = self.folder(f"update in the folder {at}", at=at)
            rows = self.run(press=True)
            opened = [r for r in rows if r["what"] == "opened"]
            self.say("the new one opens in the same folder", [r["version"] for r in opened] == [self.from_v, self.to_v] and opened[0]["exe"] == opened[1]["exe"]
                     and home.is_dir() and [p.name for p in self.case.iterdir() if p.name.startswith("Zenith-Launcher")] == [at], rows)
            self.whole(self.to_v, "updated")
            self.starts(self.to_v)
            self.done()

        for step in BEFORE + AFTER:
            self.folder(f"ended after \"{step}\"")
            rows = self.run(press=True, kill=step)
            self.say("it was", any(r.get("step") == step for r in rows), rows)
            program = self.home / PROGRAM
            if step == "program away":
                self.say("nothing has the program's name, the old one is beside it", not program.is_file() and (self.home / STAGE / OLD / PROGRAM).is_file())
                program = self.home / STAGE / OLD / PROGRAM
            self.starts(self.from_v if step in BEFORE else self.to_v, program)
            self.done()

        self.folder("the new one ends at once")
        self.stays(self.run(press=True, bad=self.to_v), "didn't open, so the old one was put back")
        self.run(press=True)
        self.whole(self.to_v, "tried again when it is right")
        self.done()

        for name in [] if LINUX else ["Zenith-Launcher-Player.exe", PROGRAM]:
            self.not_all_back(name)
        if self.newest:
            self.twice()

        (self.work / "broken").mkdir()
        self.offer(broken_program(self.new, self.work / "broken" / self.new.name))
        self.folder("the new one can't start")
        self.stays(self.run(press=True), "didn't start when it was tried")
        self.done()
        self.offer(self.good, self.good[:-9] + b"\0" * 9)
        self.folder("a broken download")
        self.stays(self.run(press=True), "SHA-256")
        self.done()
        self.offer(self.good)
        self.site.files.pop("/list")
        self.folder("no list (404)")
        rows = self.run(press=True)
        self.say("no button, and nothing is said", any(r["what"] == "asked" and r["button"] == "" for r in rows) and not any(r["what"] == "stays" for r in rows), rows)
        self.whole(self.from_v, "it stays as it was")
        self.done()
        self.offer(self.good)

        for name in [] if LINUX else [PROGRAM, "Zenith-Launcher-Player.exe"]:
            home = self.folder(f"{name} is held")
            if (home / name).is_file():
                with (home / name).open("rb"):  # as a scanner does: it can be read, not moved
                    self.stays(self.run(press=True), name + " can't be replaced", again=False)
                self.starts(self.from_v)
            self.done()
        self.no_rights()

        home = self.folder("the program alone among other files")
        for p in list(home.iterdir()):
            if p.is_file() and p.name not in (*MINE, PROGRAM, "override.cfg"):
                p.unlink()
        (home / "README.txt").write_text("of another program")
        before = seen(home)
        self.run(press=True)
        now = seen(home)
        self.say("only the program is another", {k for k in now | before if now.get(k) != before.get(k)} == {PROGRAM} and now[PROGRAM] == self.want(self.to_v)[PROGRAM], now)
        self.done()


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--out", type=pathlib.Path, required=True, help="a folder that isn't there yet")
    ap.add_argument("--old", type=pathlib.Path, help="the older launcher's trial zip (default: this working copy's, built)")
    ap.add_argument("--new", type=pathlib.Path, help="the newer launcher's trial zip (default: this working copy's with a higher version, built)")
    ap.add_argument("--public", type=pathlib.Path, help="the zip players get, to see that it reads no override.cfg (default: built, unless --old and --new are given)")
    ap.add_argument("--window", action="store_true", help="only open the older one in a window")
    ap.add_argument("--build", choices=package.SUPPORTED, help="only build the two trial zips for this system, for linux_trial.py --trials")
    args = ap.parse_args()
    work = args.out.resolve()
    if work.exists():
        print(f"{work} is there already")
        return 1
    (work / "cases").mkdir(parents=True)
    if args.build:
        print(build(work, 0, args.build), build(work, 1, args.build), sep="\n")
        return 0
    old, new = args.old or build(work, 0), args.new or build(work, 1)
    whole = not args.window and not (args.old and args.new)
    newest, public = build(work, 2) if whole and not args.new else None, args.public or (build_public(work) if whole else None)
    trial = Trial(work, old.resolve(), new.resolve(), newest, public.resolve() if public else None)
    if args.window:
        trial.folder("window")
        subprocess.Popen(trial.line(trial.home / PROGRAM, False, "", "", True), cwd=trial.case, env=trial.env())
        input('Press "Update launcher" in the window. Enter here ends the server.')
        return 0
    child_job.end_children_with_me()  # (a launcher can start another program only from a job that lets it)
    trial.all()
    print(f"{trial.passed} passed, {trial.failed} failed; {work}")
    return int(trial.failed > 0)


if __name__ == "__main__":
    sys.exit(main())
