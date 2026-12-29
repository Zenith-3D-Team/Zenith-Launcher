"""The launcher, the real Zenith (this one and the released 0.3.3) and the real Factorio on made-up saves, without a window.

  python launcher/tools/real_saves.py --zenith <folder> --old <folder of 0.3.3> [--factorio <factorio.exe>] [--port 52000]
                                      [--only in-place,made,old-first,killed,copy] [--keep]

The launcher is asked with which options it would start Zenith (tests/real_saves.gd), and exactly these are given to the real
program. What is in a world is asked of Factorio itself. Cases:

  in-place   one of Factorio's saves changed and saved in Zenith: the same file has it, the untouched one is in the backups,
             and Factorio alone finds the things; saved again there is no question and no other backup; then the same save with 0.3.3: a copy, and the original stays as it is
  made       a world made by the launcher's New world lies in Factorio's folder; Continue plays it itself; then with 0.3.3 a
             copy that goes on separately; then the world itself again
  old-first  a save played with 0.3.3 first: its copy stays a world of its own, and the original goes on as itself
  killed     Zenith ended while it plays: the launcher starts it again without a question, and nothing is lost
  copy       "Always play a copy" in Zenith's settings: a copy

Exit code 0: all passed. 75: not run (something is missing, or tests are locked on this PC). 2: the call is wrong. Else failed.
The last line says in a sentence what came out. Everything started here has ended by then. Nothing of the player's is used: every
program gets its own user folders under TEMP. Ports: 100 from --port on.
"""

from __future__ import annotations

import argparse
import json
import os
import pathlib
import re
import shutil
import socket
import struct
import subprocess
import sys
import tempfile
import time
import zipfile

LAUNCHER = pathlib.Path(__file__).resolve().parents[1]
ROOT = LAUNCHER.parent
sys.path.insert(0, str(ROOT / "tools"))

import check as checks  # noqa: E402  (the repository's)
import safe_delete  # noqa: E402
import saves_in_place_check as real  # noqa: E402
import scratch_server  # noqa: E402
import test_telemetry  # noqa: E402

NOT_RUN = 75
CASES = ("in-place", "made", "old-first", "killed", "copy")
LIMIT = 25 * 60  # seconds for everything
TAKEN = [(34197, 34201), (37600, 37602), (40000, 47300)]  # other tests' and the player's


class Missing(Exception):
    pass


class Run:
    def __init__(self, a: argparse.Namespace, top: pathlib.Path, factorio: pathlib.Path, godot: str):
        self.a, self.top, self.factorio, self.godot = a, top, factorio, godot
        self.passed = self.failed = 0
        self.end = time.time() + LIMIT
        self.programs: list[subprocess.Popen] = []
        self.port = a.port

    def check(self, ok: object, what: str) -> bool:
        self.passed += bool(ok)
        self.failed += not ok
        print(("ok    " if ok else "FAIL  ") + what, flush=True)
        return bool(ok)

    def close(self) -> None:
        for p in self.programs:
            if p.poll() is None:
                kill(p.pid)
        for pid in strays(self.top):
            kill(pid)


def kill(pid: int, tree: bool = True) -> None:
    if pid <= 0:  # (no program's number: off Windows a whole group's, or all the user has)
        return
    if os.name == "nt":
        subprocess.run(["taskkill", "/F", *(["/T"] if tree else []), "/PID", str(pid)], capture_output=True, creationflags=real.HIDDEN)
    else:
        try:
            os.kill(pid, 9)
        except ProcessLookupError:
            pass


def strays(folder: pathlib.Path) -> list[int]:
    """The Factorios that still run with something of this folder on their command line."""
    if os.name == "nt":
        ask = "Get-CimInstance Win32_Process -Filter \"Name='factorio.exe'\" | ForEach-Object { \"$($_.ProcessId) $($_.CommandLine)\" }"
        said = subprocess.run(["powershell.exe", "-NoProfile", "-NonInteractive", "-Command", ask], capture_output=True, text=True, errors="replace", creationflags=real.HIDDEN).stdout
    else:
        said = subprocess.run(["ps", "-A", "-o", "pid=,args="], capture_output=True, text=True).stdout
    here = str(folder).replace("\\", "/").lower()
    lines = [x.strip().split(" ", 1) for x in said.splitlines() if x.strip()]
    return [int(x[0]) for x in lines if len(x) == 2 and x[0].isdigit() and "factorio" in x[1].lower() and here in x[1].replace("\\", "/").lower() and int(x[0]) != os.getpid()]


class Player:
    """A made-up player: Factorio's saves folder, Zenith's user folder, the launcher's settings."""

    def __init__(self, run: Run, name: str):
        self.run, self.dir = run, run.top / name
        self.env = real.own_env(self.dir / "user")
        user = self.dir / "user"
        self.saves = user / ("APPDATA/Factorio/saves" if os.name == "nt" else "HOME/.factorio/saves")
        self.zenith = user / ("APPDATA/Godot/app_userdata/Zenith" if os.name == "nt" else "HOME/.local/share/godot/app_userdata/Zenith")
        self.own = self.zenith / "saves"  # what an older Zenith plays, and the launcher's copies
        for d in (self.saves, self.zenith / "server-data/mods"):
            d.mkdir(parents=True)
        (self.zenith / "server-data/mods/mod-list.json").write_text(json.dumps({"mods": [{"name": n, "enabled": True} for n in ("base", "factorio-3d-bridge")]
            + [{"name": n, "enabled": False} for n in ("space-age", "quality", "elevated-rails", "recycler")]}), encoding="utf-8")
        self.settings()

    def settings(self, **more: object) -> None:
        lines = "".join(f"{k}={json.dumps(v)}\n" for k, v in {"executable": self.run.factorio.as_posix(), **more}.items())
        (self.zenith / "settings.cfg").write_text("[factorio]\n\n" + lines, encoding="utf-8")

    def tick(self, save: pathlib.Path) -> None:
        """As with "Every time" and "Don't ask again" on "Back up and save": there is nobody here to answer the question that Zenith
        has before its first write to a save."""
        self.backs_up("every")
        with zipfile.ZipFile(save) as z:
            mark = next((f"{i.CRC:08x}" for i in z.infolist() if i.filename.endswith("/level-init.dat")), "")
        file = self.zenith / "save-choices.json"
        said = json.loads(file.read_text(encoding="utf-8")) if file.exists() else {}
        path = save.as_posix()
        key = (path.lower() if os.name == "nt" else path) + "|" + mark
        said.setdefault("worlds", {}).setdefault(key, {}).update(path=path, name=save.stem, mark=mark, choice="backup")
        file.write_text(json.dumps(said), encoding="utf-8")

    def backs_up(self, when: str) -> None:
        """Zenith's Settings, "Back up before saving": "first" (its default) or "every"."""
        file = self.zenith / "settings.cfg"
        text = re.sub(r"(?m)^backup_when=.*\n", "", file.read_text(encoding="utf-8"))
        file.write_text(text.replace("[factorio]\n", f'[factorio]\n\nbackup_when="{when}"\n', 1), encoding="utf-8")

    def launcher(self, version: pathlib.Path, *what: str, save_at: int = 0, end_at: int = 14) -> dict:
        self.run.port = port = self.run.port + 8 if self.run.port + 16 < self.run.a.port + 100 else self.run.a.port + 8
        extra = f"--addons=off --update-check=off --port-base={port} --menu-exit-after={end_at} --menu-quit-after-exit" + (f" --menu-save-after={save_at}" if save_at else "")
        s = self.dir / "launcher"
        s.mkdir(exist_ok=True)
        r = subprocess.run([self.run.godot, "--headless", "--audio-driver", "Dummy", "--path", str(LAUNCHER / "app"), "--log-file", str(s / "godot.log"), "-s", "res://tests/real_saves.gd", "--",
                            "--offline", f"--zenith-user-dir={self.zenith.as_posix()}", f"--library-dir={(self.dir / 'none').as_posix()}", f"--config={(s / 'launcher.cfg').as_posix()}",
                            f"--cache-dir={(s / 'cache').as_posix()}", f"--pictures-dir={(s / 'pictures').as_posix()}", f"--version-dir={version.as_posix()}", "--extra=" + extra, *what],
                           env=self.env, capture_output=True, text=True, encoding="utf-8", errors="replace", stdin=subprocess.DEVNULL, creationflags=real.HIDDEN, timeout=180)
        said = [x for x in r.stdout.splitlines() if x.startswith("OUT ")]
        if not said:
            raise real.Failed("the launcher said nothing: " + (r.stdout + r.stderr)[-1500:])
        return json.loads(said[0][4:])

    def options(self, said: dict) -> list[str]:
        return [x for x in said["line"] if x.startswith(("--menu-launch=", "--menu-new=", "--play-in-place=", "--new-worlds=", "--save-mode=", "--saves-dir="))]

    def play(self, said: dict, give: tuple[str, int] | None = None, ask: str = "", die: bool = False) -> tuple[int, str]:
        """The real program with the launcher's line. `give`: things put into the character's hands; `ask`: how many of these it
        has before that. `die`: Zenith alone is ended once an autosave has been written. How many, and Zenith's log."""
        log = self.dir / f"zenith-{time.time_ns()}.log"
        theirs = self.zenith / "server-data/factorio-current.log"
        theirs.unlink(missing_ok=True)
        line = said["line"]
        if not line:
            raise real.Failed("the launcher started nothing")
        p = subprocess.Popen([line[0], "--headless", "--audio-driver", "Dummy", "--log-file", str(log), *line[1:]], env=self.env, stdin=subprocess.DEVNULL,
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, creationflags=real.HIDDEN)
        self.run.programs.append(p)
        began = time.time()
        text = lambda: log.read_text("utf-8", "replace") if log.exists() else ""  # (whole only once Zenith has ended: a release build keeps it back)
        port = 0
        while not port:
            if p.poll() is not None or time.time() > min(began + 240, self.run.end):
                raise real.Failed("Zenith started no Factorio: " + text()[-1500:])
            time.sleep(0.2)
            now = theirs.read_text("utf-8", "replace") if theirs.exists() else ""
            port = int((re.findall(r"Starting RCON interface at IP ADDR:\(\{127\.0\.0\.1:(\d+)\}\)", now) or [0])[-1])
        console = Console(port, (self.zenith / "server-data/rcon-password.txt").read_text(encoding="utf-8").strip())
        until = time.time() + 120
        while (there := console.lua("rcon.print(storage.f3d and storage.f3d.puppet and storage.f3d.puppet.valid and 'yes' or 'no')", 2)) != "yes":
            if time.time() > until:
                raise real.Failed(f"there is no character in the world ({there}): " + text()[-800:])
            time.sleep(0.3)
        had = int(console.lua(f"rcon.print(storage.f3d.puppet.get_item_count('{ask}'))") or -1) if ask else 0
        if give:
            now = console.lua(f"storage.f3d.puppet.insert{{name='{give[0]}', count={give[1]}}} rcon.print(storage.f3d.puppet.get_item_count('{give[0]}'))")
            if int(now or 0) < give[1]:
                raise real.Failed(f"the character has {now} of {give[1]} {give[0]}")
        console.s.close()
        if die:
            at = time.time()
            while not any(whole(f) and f.stat().st_mtime > at + 1 for f in (self.zenith / "server-data/playing").glob("_autosave*.zip") if ".tmp" not in f.name):
                if p.poll() is not None or time.time() > min(at + 200, self.run.end):
                    raise real.Failed("no autosave came: " + text()[-800:])
                time.sleep(0.5)
            kill(p.pid, tree=False)
            p.wait(30)
            until = time.time() + 60  # its own watchdog ends the server
            while strays(self.dir) and time.time() < until:
                time.sleep(1)
            return had, text()
        try:
            p.wait(min(180, max(1, self.run.end - time.time())))
        except subprocess.TimeoutExpired:
            raise real.Failed("Zenith didn't end: " + text()[-1500:]) from None
        return had, text()


def whole(save: pathlib.Path) -> bool:
    try:
        with zipfile.ZipFile(save) as z:
            return any(n.split("/")[-1].startswith("level.dat") for n in z.namelist())
    except (OSError, zipfile.BadZipFile):
        return False


def is_same(a: str | pathlib.Path, b: pathlib.Path) -> bool:
    return os.path.normcase(os.path.normpath(a)) == os.path.normcase(os.path.normpath(b))


class Console:
    """Factorio's console, over one connection for a whole session: it can leave the first Lua command without an answer, and a
    connection that waits for one keeps the next from being heard."""

    def __init__(self, port: int, password: str):
        self.s = socket.create_connection(("127.0.0.1", port), timeout=10)
        self.got, self.n = b"", 1
        self.send(3, password)
        self.answer(5)

    def send(self, kind: int, body: str) -> None:
        data = struct.pack("<ii", self.n, kind) + body.encode() + b"\0\0"
        self.s.sendall(struct.pack("<i", len(data)) + data)

    def answer(self, seconds: float) -> str | None:
        """What came for the last command, None when nothing did."""
        until = time.time() + seconds
        while time.time() < until:
            if len(self.got) >= 4 and len(self.got) >= 4 + (size := struct.unpack("<i", self.got[:4])[0]):
                data, self.got = self.got[4:4 + size], self.got[4 + size:]
                if struct.unpack("<i", data[:4])[0] == self.n:
                    return data[8:-2].decode("utf-8", "replace").strip()
                continue
            self.s.settimeout(max(0.05, until - time.time()))
            try:
                part = self.s.recv(4096)
            except socket.timeout:
                break
            if not part:
                raise real.Failed("Factorio closed its console")
            self.got += part
        return None

    def lua(self, code: str, seconds: float = 5) -> str | None:
        self.n += 1
        self.send(2, "/sc __factorio-3d-bridge__ " + code)
        return self.answer(seconds)


def value(options: list[str], name: str) -> str:
    return next((o[len(name) + 1:] for o in options if o.startswith(name + "=")), "")


def carried(run: Run, player: Player, save: pathlib.Path, what: str) -> int:
    """How many of these the save's own player has, by Factorio alone."""
    alone = real.Factorio(run.factorio, player.dir, run.a.port + 1)
    return sum(int(n) for name, n in alone.read(save, what)["players"][0]["items"].items() if name.endswith(":" + what))


# --- the cases --------------------------------------------------------------------------------------------------------

def case_in_place(run: Run, plain: pathlib.Path) -> None:
    me = Player(run, "in-place")
    save = me.saves / "Wörld é.zip"
    shutil.copyfile(plain, save)
    first = save.read_bytes()
    me.tick(save)
    said = me.launcher(run.a.zenith, "--play=" + save.as_posix(), save_at=12, end_at=22)
    run.check(said["in_place"] and [o.split("=")[0] for o in me.options(said)] == ["--play-in-place"] and is_same(value(me.options(said), "--play-in-place"), save), "the launcher gives the save itself: " + str([o.split("/")[-1] for o in me.options(said)]))
    _, log = me.play(said, give=("concrete", 111))
    run.check(save.read_bytes() != first and "saved into" in log, "saved in Zenith, the same file has it")
    backups = list((me.zenith / "save-backups").glob("*.zip"))
    run.check([b.read_bytes() for b in backups].count(first) == 1, f"the untouched save is in the backups, byte for byte ({len(backups)} there)")
    run.check(carried(run, me, save, "concrete") >= 111, "and Factorio alone finds in it what was picked up in Zenith")
    said = me.launcher(run.a.zenith, save_at=0)
    run.check([(pathlib.Path(s[0]).name, s[1], s[2]) for s in said["saves"]] == [(save.name, "factorio", True)] and is_same(said["last"], save), f"the launcher shows this one save, as the last world, and no copy: {[s[0].split('/')[-1] for s in said['saves']]}")
    # Again, with Zenith's own default: there is a backup from before its first write, so Save just saves.
    now = save.read_bytes()
    me.backs_up("first")
    said = me.launcher(run.a.zenith, "--continue", save_at=12, end_at=22)
    had, log = me.play(said, give=("landfill", 33), ask="concrete")
    after = list((me.zenith / "save-backups").glob("*.zip"))
    run.check(had >= 111 and "saved into" in log and save.read_bytes() != now and sorted(after) == sorted(backups), f"the next time Save just saves: no question, and no other backup ({len(after)} there)")
    # The same save with 0.3.3.
    now = save.read_bytes()
    said = me.launcher(run.a.old, "--play=" + save.as_posix(), save_at=8, end_at=16)
    copy = me.own / save.name
    run.check(not said["in_place"] and is_same(value(me.options(said), "--menu-launch"), copy) and str(me.saves.as_posix()).lower() not in str(said["line"]).lower(), "with 0.3.3 chosen it is given a copy")
    had, log = me.play(said, give=("landfill", 77), ask="concrete")
    run.check("menu: save game: saved" in log and copy.read_bytes() != now and had >= 111, "0.3.3 plays the copy, with all that was in the save, and saves it")
    run.check(save.read_bytes() == now, "and the original is byte for byte the same")


def case_made(run: Run, _plain: pathlib.Path) -> None:
    me = Player(run, "made")
    said = me.launcher(run.a.zenith, "--new=Mine")
    run.check(me.options(said)[1:] == ["--new-worlds=factorio", "--save-mode=in-place"], f"New world: {me.options(said)}")
    me.play(said)
    save = me.saves / "Mine.zip"
    if not run.check(save.exists() and whole(save) and not list(me.own.glob("*.zip")), "the world lies among Factorio's saves"):
        return
    me.tick(save)
    first = save.read_bytes()
    said = me.launcher(run.a.zenith, "--continue", save_at=12, end_at=22)
    run.check(is_same(value(me.options(said), "--play-in-place"), save), "Continue plays the world itself")
    me.play(said, give=("concrete", 111))
    run.check(save.read_bytes() != first and not list(me.own.glob("*.zip")), "saved in the same file, and there is no copy")
    now = save.read_bytes()
    said = me.launcher(run.a.old, "--play=" + save.as_posix(), "--words=" + save.as_posix(), save_at=8, end_at=16)
    copy = me.own / "Mine.zip"
    run.check(is_same(value(me.options(said), "--menu-launch"), copy) and "the two go on separately" in said["words"], "with 0.3.3 chosen a copy, and the launcher says that the two go on separately: " + said["words"])
    had, log = me.play(said, give=("landfill", 77), ask="concrete")
    run.check(had == 111 and "menu: save game: saved" in log and save.read_bytes() == now, "0.3.3 plays and saves the copy, and the world is byte for byte the same")
    played = copy.read_bytes()
    said = me.launcher(run.a.zenith, "--play=" + save.as_posix())
    run.check(is_same(value(me.options(said), "--play-in-place"), save) and [pathlib.Path(s[0]).name for s in said["saves"]].count("Mine.zip") == 2, "back with this one the world itself again, and the copy is a save of its own")
    had, _ = me.play(said, ask="landfill")
    run.check(had == 0 and copy.read_bytes() == played, "what was done in the copy isn't in the world, and the copy is as 0.3.3 left it")


def case_old_first(run: Run, plain: pathlib.Path) -> None:
    me = Player(run, "old-first")
    save = me.saves / "Two.zip"
    shutil.copyfile(plain, save)
    first = save.read_bytes()
    said = me.launcher(run.a.old, "--play=" + save.as_posix(), save_at=8, end_at=16)
    me.play(said, give=("landfill", 77))
    copy = me.own / "Two.zip"
    played = copy.read_bytes()
    run.check(save.read_bytes() == first and played != first, "0.3.3 first: it played and saved a copy")
    me.tick(save)
    said = me.launcher(run.a.zenith, "--play=" + save.as_posix(), save_at=12, end_at=22)
    run.check(is_same(value(me.options(said), "--play-in-place"), save), "then this one: the original goes on as itself")
    had, _ = me.play(said, give=("concrete", 111), ask="landfill")
    run.check(had == 0 and save.read_bytes() != first and copy.read_bytes() == played, "it is saved in its own file, and the copy is as 0.3.3 left it")
    said = me.launcher(run.a.zenith, "--play=" + copy.as_posix())
    run.check(is_same(value(me.options(said), "--menu-launch"), copy), "the copy can be played as a world of its own")
    had, _ = me.play(said, ask="landfill")
    run.check(had == 77, "with what was done in it")


def case_killed(run: Run, plain: pathlib.Path) -> None:
    me = Player(run, "killed")
    save = me.saves / "Evening.zip"
    shutil.copyfile(plain, save)
    first = save.read_bytes()
    me.settings(autosave_interval=1)
    me.tick(save)
    said = me.launcher(run.a.zenith, "--play=" + save.as_posix(), end_at=900)
    me.play(said, give=("concrete", 111), die=True)
    playing = me.zenith / "server-data/playing"
    there = {f.name: f.read_bytes() for f in playing.rglob("*.zip")}
    run.check(save.read_bytes() == first and any(n.startswith("_autosave") for n in there), f"Zenith was ended while it played: the save is untouched, the evening is in an autosave ({', '.join(there)})")
    said = me.launcher(run.a.zenith, "--play=" + save.as_posix(), save_at=12, end_at=22)
    run.check(not said["asked"] and is_same(value(me.options(said), "--play-in-place"), save), "the launcher starts it again and asks nothing itself")
    run.check({f.name: f.read_bytes() for f in playing.rglob("*.zip")} == there and save.read_bytes() == first and not list(me.own.glob("*.zip")), "and has touched nothing before that")
    had, log = me.play(said, give=("landfill", 77), ask="concrete")
    run.check(had == 111, f"Zenith goes on with the evening: {had} of 111 concrete; " + " | ".join(x for x in log.splitlines() if x.startswith("world:"))[:300])
    # Saving what comes from an autosave always asks, and nobody is there: Zenith keeps it, and has it again the next time.
    run.check(save.read_bytes() == first, "nobody answers whether it goes into the save, so the save stays as it is")
    had, _ = me.play(me.launcher(run.a.zenith, "--continue"), ask="landfill")
    run.check(had == 77 and save.read_bytes() == first, f"and with Continue all of it is there again, the evening before and what came after it: {had} of 77 landfill")


def case_copy(run: Run, plain: pathlib.Path) -> None:
    me = Player(run, "copy")
    save = me.saves / "Kept.zip"
    shutil.copyfile(plain, save)
    first = save.read_bytes()
    me.settings(save_mode="copy")
    said = me.launcher(run.a.zenith, "--play=" + save.as_posix(), save_at=10, end_at=20)
    copy = me.own / "Kept.zip"
    run.check(not said["in_place"] and is_same(value(me.options(said), "--menu-launch"), copy), "\"Always play a copy\": the launcher gives a copy")
    me.play(said, give=("concrete", 111))
    run.check(save.read_bytes() == first and copy.read_bytes() != first, "Zenith saves into the copy, and the original is byte for byte the same")


# --- the run ----------------------------------------------------------------------------------------------------------

def main() -> int:
    sys.stdout.reconfigure(errors="replace")  # type: ignore[union-attr]  # a console that has no ö
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--zenith", type=pathlib.Path, required=True, help="folder of a Zenith that plays saves as they are")
    ap.add_argument("--old", type=pathlib.Path, required=True, help="folder of the released 0.3.3")
    ap.add_argument("--factorio", help="factorio.exe or its folder (found by itself otherwise)")
    ap.add_argument("--port", type=int, default=52000)
    ap.add_argument("--only", default=",".join(CASES))
    ap.add_argument("--keep", action="store_true", help="keep the folder with the worlds and logs")
    a = ap.parse_args()
    wanted = a.only.split(",")
    if any(x not in CASES for x in wanted):
        ap.error(f"cases: {', '.join(CASES)}")
    if not 1024 <= a.port <= 65400 or any(a.port <= last and a.port + 100 >= first for first, last in TAKEN):
        ap.error("--port and the 100 after it must be clear of " + ", ".join(f"{x} to {y}" for x, y in TAKEN))
    test_telemetry.refuse_if_locked()
    a.zenith, a.old = a.zenith.resolve(), a.old.resolve()
    exe = "Zenith.exe" if os.name == "nt" else "Zenith.x86_64"
    given = pathlib.Path(a.factorio) if a.factorio else None
    if given and given.is_dir():
        given = given / ("bin/x64/factorio.exe" if os.name == "nt" else "bin/x64/factorio")
    factorio, godot = scratch_server.find_factorio(given), checks.godot_path()
    for there, what in ((factorio, "Factorio"), (godot, "Godot 4.8 ($GODOT)"), ((a.zenith / exe).is_file(), f"{exe} in {a.zenith}"), ((a.old / exe).is_file(), f"{exe} in {a.old}"),
                        ((a.zenith / "mod/factorio-3d-bridge/scripts/save_back.lua").is_file(), "save_back.lua in " + str(a.zenith))):
        if not there:
            print(f"Not run: {what} isn't there.")
            return NOT_RUN
    top = pathlib.Path(tempfile.mkdtemp(prefix="zenith-real-saves-"))
    run = Run(a, top, factorio, godot)
    broken = []
    try:
        me = Player(run, "first")
        if not me.launcher(a.zenith)["in_place"] or me.launcher(a.old)["in_place"]:
            raise Missing("the Zenith given with --zenith doesn't name play-in-place in its pack, or the one with --old does")
        plain = real.make_plain(factorio, top / "make", a.port)
        for name in wanted:
            began, before = time.time(), run.failed
            try:
                globals()["case_" + name.replace("-", "_")](run, plain)
            except (real.Failed, subprocess.TimeoutExpired, OSError, IndexError, ValueError, KeyError) as e:
                run.check(False, f"stopped: {e!r}")
            broken += [name] if run.failed > before else []
            print(f"--- {name}: {time.time() - began:.0f} s", flush=True)
    except Missing as e:
        print(f"Not run: {e}.")
        return NOT_RUN
    except (real.Failed, subprocess.TimeoutExpired, OSError) as e:
        run.check(False, f"stopped: {e!r}")
        broken.append("the start")
    finally:
        run.close()
        time.sleep(1)
        if a.keep or run.failed:
            print(f"kept: {top}")
        else:
            safe_delete.remove_tree(top)
    if run.failed:
        print(f"Failed: {run.failed} of {run.passed + run.failed} checks of the launcher with the real programs, in {', '.join(broken)}.")
        return 1
    print(f"Passed: the launcher, both Zeniths and Factorio kept every save where it belongs, {run.passed} checks in {len(wanted)} cases.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
