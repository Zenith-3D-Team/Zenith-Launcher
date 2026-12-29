"""A new world and the mods of a world, made in the launcher and played by this repository's Zenith with the real Factorio, no window.

  python launcher/tools/worlds_live_check.py [--factorio <factorio.exe>] [--port 52000] [--keep] [--only new|combined]

The launcher asks Factorio what a new world can be set to, has it draw the map, and presses Create and play; Zenith (client/) is
started with exactly the launcher's line, and what the world got is asked of Factorio itself. Then a mod of that world is turned off
and another on in the launcher, and the world is played again. Then a world in Zenith's own folder is moved among Factorio's by Zenith
(--combine-saves=now), and the launcher renames, copies, backs up, restores and deletes it there. The mods are made up here. Everything lies in a folder under TEMP;
nothing of the player's is used. Ports: 100 from --port on.

Exit code 0: all passed. 75: not run (something is missing, or tests are locked on this PC). Else failed.
"""

from __future__ import annotations

import argparse
import json
import pathlib
import subprocess
import sys
import tempfile
import time
import zipfile

LAUNCHER = pathlib.Path(__file__).resolve().parents[1]
ROOT = LAUNCHER.parent
sys.path[:0] = [str(ROOT / "tools"), str(LAUNCHER / "tools")]

import check as checks  # noqa: E402  (the repository's: tools/ is first on the way)
import real_saves as rs  # noqa: E402
import safe_delete  # noqa: E402
import saves_in_place_check as real  # noqa: E402
import scratch_server  # noqa: E402
import test_telemetry  # noqa: E402

ORE = """
data:extend{{type="autoplace-control", name="live-ore", category="resource", richness=true, order="z", localised_name="Live ore"}}
local places = require("resource-autoplace")
places.initialize_patch_set("live-ore", true)
local r = table.deepcopy(data.raw.resource["iron-ore"])
r.name = "live-ore"
r.autoplace = places.resource_autoplace_settings{name="live-ore", order="b", base_density=10, has_starting_area_placement=true, regular_rq_factor_multiplier=1.1, starting_rq_factor_multiplier=1.5}
data:extend{r}
local m = data.raw.planet.nauvis.map_gen_settings
m.autoplace_controls["live-ore"] = {}
m.autoplace_settings.entity.settings["live-ore"] = {}
"""


class Player(rs.Player):
    """As real_saves.py's, with mods of its own and the launcher driven by tests/worlds_live.gd."""

    def __init__(self, run: rs.Run, name: str = "live"):
        super().__init__(run, name)
        self.mods = self.saves.parent / "mods"
        self.mods.mkdir(parents=True)
        for name, of, needs, lua in (("live-lib", "2.1", ["base"], ""), ("live-ore", "2.1", ["base", "live-lib"], ORE), ("live-extra", "2.1", ["base"], ""), ("live-old", "2.0", ["base"], "")):
            with zipfile.ZipFile(self.mods / f"{name}_1.0.0.zip", "w") as z:
                z.writestr(f"{name}_1.0.0/info.json", json.dumps({"name": name, "version": "1.0.0", "title": name, "author": "check", "factorio_version": of, "dependencies": needs}))
                z.writestr(f"{name}_1.0.0/data.lua", lua)
        self.list = self.mods / "mod-list.json"
        off = ("space-age", "quality", "elevated-rails", "recycler", "live-extra")
        self.list.write_text(json.dumps({"mods": [{"name": "base", "enabled": True}] + [{"name": n, "enabled": False} for n in off]}), encoding="utf-8")
        self.version = self.dir / "Zenith of here"
        self.version.mkdir()
        (self.version / ("Zenith.exe" if rs.os.name == "nt" else "Zenith.x86_64")).write_text("x")
        (self.version / "BUILD.json").write_text('{"version": "0.3.4", "channel": "public"}', encoding="utf-8")
        part = self.version / "mod/factorio-3d-bridge/scripts/save_back.lua"
        part.parent.mkdir(parents=True)
        part.write_text("")

    def ask(self, *what: str, end_at: int = 14, save_at: int = 0, more: str = "") -> dict:
        self.run.port = port = self.run.port + 8
        extra = f"--addons=off --update-check=off --port-base={port} --menu-exit-after={end_at} --menu-quit-after-exit" + (f" --menu-save-after={save_at}" if save_at else "") + more
        s = self.dir / "launcher"
        s.mkdir(exist_ok=True)
        r = subprocess.run([self.run.godot, "--headless", "--audio-driver", "Dummy", "--path", str(LAUNCHER / "app"), "--log-file", str(s / "godot.log"), "-s", "res://tests/worlds_live.gd", "--",
                            "--offline", f"--zenith-user-dir={self.zenith.as_posix()}", f"--library-dir={(self.dir / 'none').as_posix()}", f"--config={(s / 'launcher.cfg').as_posix()}",
                            f"--cache-dir={(s / 'cache').as_posix()}", f"--pictures-dir={(s / 'pictures').as_posix()}", f"--version-dir={self.version.as_posix()}", "--extra=" + extra, *what],
                           env=self.env, capture_output=True, text=True, encoding="utf-8", errors="replace", stdin=subprocess.DEVNULL, creationflags=real.HIDDEN, timeout=600)
        said = [x for x in r.stdout.splitlines() if x.startswith("OUT ")]
        if not said:
            raise real.Failed("the launcher said nothing: " + (r.stdout + r.stderr)[-2500:])
        errors = [x for x in (r.stdout + r.stderr).splitlines() if "SCRIPT ERROR" in x or "ERROR:" in x]
        self.run.check(not errors, f"the launcher ran without an error of its own {errors[:3]}")
        return json.loads(said[0][4:])

    def dont_save(self) -> None:
        """The player's "Don't save" when Zenith asks at the end. Nobody answers here, so it keeps what came after the last save."""
        for f in (self.zenith / "server-data/playing/kept").glob("*"):
            f.unlink()

    def world(self, said: dict, questions: dict[str, str]) -> tuple[dict, str]:
        """This repository's Zenith with the launcher's line; what Factorio answers in it; until it has ended."""
        line = said["line"]
        if not line:
            raise real.Failed(f"the launcher started nothing: {said}")
        log = self.dir / f"zenith-{time.time_ns()}.log"
        theirs = self.zenith / "server-data/factorio-current.log"
        theirs.unlink(missing_ok=True)
        options = line[line.index("--") + 1:]
        p = subprocess.Popen([self.run.godot, "--headless", "--audio-driver", "Dummy", "--path", str(ROOT / "client"), "--log-file", str(log), "--", f"--server-data={(self.zenith / 'server-data').as_posix()}", *options], env=self.env,
                             stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, creationflags=real.HIDDEN)
        self.run.programs.append(p)
        text = lambda: log.read_text("utf-8", "replace") if log.exists() else ""  # noqa: E731
        port, until = 0, time.time() + 240
        while not port:
            if p.poll() is not None or time.time() > until:
                raise real.Failed("Zenith started no Factorio: " + text()[-2500:])
            time.sleep(0.2)
            now = theirs.read_text("utf-8", "replace") if theirs.exists() else ""
            port = int((rs.re.findall(r"Starting RCON interface at IP ADDR:\(\{127\.0\.0\.1:(\d+)\}\)", now) or [0])[-1])
        console = rs.Console(port, (self.zenith / "server-data/rcon-password.txt").read_text(encoding="utf-8").strip())
        until = time.time() + 120
        while console.lua("rcon.print('here')", 2) != "here":
            if time.time() > until:
                raise real.Failed("Factorio doesn't answer: " + text()[-800:])
        answers = {name: console.lua("rcon.print(%s)" % code, 20) for name, code in questions.items()}
        console.s.close()
        p.wait(240)
        return answers, text()


ACTIVE = "(function() local t = {} for n in pairs(script.active_mods) do t[#t+1] = n end table.sort(t) return table.concat(t, ' ') end)()"


def go(run: rs.Run) -> None:
    me = Player(run)
    list_before = me.list.read_bytes()
    pack = subprocess.run([run.godot, "--headless", "--path", str(LAUNCHER / "app"), "--log-file", str(me.dir / "pack.log"), "-s", "res://tests/worlds_live_pack.gd", "--",
                           f"--out={(me.version / 'Zenith.pck').as_posix()}", f"--sign={(ROOT / 'client/data/launcher.json').as_posix()}"], capture_output=True, text=True, creationflags=real.HIDDEN, timeout=120)
    if not (me.version / "Zenith.pck").is_file():
        raise real.Failed("no pack: " + pack.stdout[-800:] + pack.stderr[-800:])

    said = me.ask("--live=new")
    run.check(said["wrong"] == "" and sorted(said["on"]) == ["base", "live-lib", "live-ore"] and "live-old" in said["left"], f"as in the player's Factorio, but for the mod of 2.0: {said['on']}, {said['left']} {said['wrong']}")
    run.check("nauvis/resource/Live ore" in said["controls"] and "nauvis/resource/Coal" in said["controls"], f"a mod's resource is among the options ({len(said['controls'])})")
    run.check("Death world" in said["presets"] and len(said["types"]) >= 2, f"presets {said['presets']}, map types {said['types']}")
    run.check(set(said["none"]) >= {"base"} and not any(n.startswith("live") for n in said["none"]) and "nauvis/resource/Live ore" not in said["controls_none"], f"without mods: {said['none']}")
    if "space-age" in said["none"]:
        run.check("vulcanus" in said["planets"] and any(c.startswith("vulcanus/") for c in said["controls_none"]) and said["pictures"].get("vulcanus", {}).get("ok"), f"with Space Age the planets and their own settings: {said['planets']}")
    for name, p in said["pictures"].items():
        run.check(p["ok"] and p["colours"] > 5, f"a picture of {name}: {p}")
    run.check(said["bad_exchange"].startswith("Factorio doesn't take this"), f"an exchange string that isn't one: {said['bad_exchange'][:160]}")
    run.check(not list((me.dir / "launcher/cache").rglob("*.png")), "no picture stays")

    ask = {"mods": ACTIVE, "size": "game.surfaces.nauvis.map_gen_settings.width .. ' ' .. game.surfaces.nauvis.map_gen_settings.height .. ' ' .. game.surfaces.nauvis.map_gen_settings.seed",
           "coal": "game.surfaces.nauvis.map_gen_settings.autoplace_controls.coal.size .. ' ' .. game.surfaces.nauvis.count_entities_filtered{name='coal'}",
           "ore": "game.surfaces.nauvis.map_gen_settings.autoplace_controls['live-ore'].size .. ' ' .. game.surfaces.nauvis.count_entities_filtered{name='live-ore'}",
           "bases": "game.surfaces.nauvis.map_gen_settings.autoplace_controls['enemy-base'].size",
           "map": "game.map_settings.pollution.diffusion_ratio .. ' ' .. game.difficulty_settings.technology_price_multiplier"}
    got, log = me.world(said, ask)
    run.check(got["mods"] == "base factorio-3d-bridge live-lib live-ore", f"the new world has exactly these mods and the bridge: {got['mods']}")
    run.check(got["size"] == "400 300 77", f"its width, height and seed: {got['size']}")
    run.check(str(got["coal"]).split() == ["0", "0"] and str(got["ore"]).startswith("6 ") and int(str(got["ore"]).split()[1]) > 0, f"no coal ({got['coal']}), much of the mod's ore ({got['ore']})")
    run.check(float(got["bases"] or 0) > 1.5, f"the preset's enemy bases: {got['bases']}")
    run.check(str(got["map"]) == "0.05 3", f"pollution and difficulty: {got['map']}")
    able = "combine-saves" in json.loads((ROOT / "client/data/launcher.json").read_text(encoding="utf-8"))["options"]
    save = (me.saves / "Zenith" if able else me.saves) / "Live.zip"  # (there is no world in Zenith's own folder)
    if not run.check(save.exists() and rs.whole(save), "the world lies among Factorio's saves"):
        raise real.Failed(log[-2500:])
    run.check(me.list.read_bytes() == list_before, "the player's own list of mods is as it was")

    me.tick(save)
    said = me.ask("--live=play", f"--save={save.as_posix()}", end_at=22, save_at=12)
    me.world(said, {"mods": ACTIVE})
    before = save.read_bytes()
    said = me.ask("--live=mods", f"--save={save.as_posix()}")
    run.check(sorted(said["has"]) == ["base", "live-lib", "live-ore"] and said["missing"] == {}, f"the launcher reads the world's mods: {said}")
    # live-lib is taken out of the folder for a moment: it is missing then.
    lib = me.mods / "live-lib_1.0.0.zip"
    server = me.zenith / "server-data/mods/live-lib_1.0.0.zip"
    kept, linked = lib.read_bytes(), server.exists()
    lib.unlink()
    if linked:
        server.unlink()
    said = me.ask("--live=mods", f"--save={save.as_posix()}")
    run.check(list(said["missing"]) == ["live-lib"], f"a missing one is named: {said['missing']}")
    lib.write_bytes(kept)
    said = me.ask("--live=mods", f"--save={save.as_posix()}", "--turn=live-ore:off,live-extra:on")
    run.check("newer progress" in said["saved"], f"while Zenith keeps more of this world than the save has, nothing is changed: {said['saved']}")
    me.dont_save()
    said = me.ask("--live=mods", f"--save={save.as_posix()}", "--turn=live-ore:off,live-extra:on")
    run.check(said["saved"] == "" and before in [pathlib.Path(b).read_bytes() for b in said["backups"]], f"a change is kept, and the backup is the save byte for byte: {said.get('saved')}")
    run.check(save.read_bytes() == before, "the save itself isn't touched")

    said = me.ask("--live=play", f"--save={save.as_posix()}", end_at=30, save_at=20)
    got, log = me.world(said, {"mods": ACTIVE, "ore": "tostring(prototypes.entity['live-ore'])"})
    run.check(got["mods"] == "base factorio-3d-bridge live-extra live-lib", f"played again it has the other mods: {got['mods']}")
    run.check(got["ore"] == "nil", "and the ore of the one that is off is gone")
    run.check(save.read_bytes() != before, "Zenith saved the world: " + " | ".join(x for x in log.splitlines() if "saved" in x)[:300])
    said = me.ask("--live=mods", f"--save={save.as_posix()}")
    run.check(sorted(said["has"]) == ["base", "live-extra", "live-lib"], f"now the save itself has them: {said['has']}")
    run.check(me.list.read_bytes() == list_before, "the player's own list of mods is as it was, still")

    me.dont_save()
    said = me.ask("--live=new", "--seed-0")
    run.check(said["pictures"]["seed_0"]["is"] == said["pictures"]["seed_0_again"]["is"], "seed 0 has the same picture every time")
    got, log = me.world(said, {"size": ask["size"]})
    run.check(got["size"] == "400 300 0", f"seed 0 makes the world of seed 0, as in the picture: {got['size']}")


def combined(run: rs.Run) -> None:
    me = Player(run, "combined")
    options = json.loads((ROOT / "client/data/launcher.json").read_text(encoding="utf-8"))["options"]
    if not run.check("combine-saves" in options, f"this Zenith can move its worlds: {options}"):
        return
    subprocess.run([run.godot, "--headless", "--path", str(LAUNCHER / "app"), "--log-file", str(me.dir / "pack.log"), "-s", "res://tests/worlds_live_pack.gd", "--",
                    f"--out={(me.version / 'Zenith.pck').as_posix()}", f"--sign={(ROOT / 'client/data/launcher.json').as_posix()}"], capture_output=True, creationflags=real.HIDDEN, timeout=120)
    # As with Zenith 0.3.3: a world in Zenith's own folder.
    old = me.zenith / "saves/Live.zip"
    own = f"--saves-dir={old.parent.as_posix()}"  # (Zenith from a checkout has them in server/saves)
    size = {"seed": "game.surfaces.nauvis.map_gen_settings.seed", "tick": "game.tick"}
    got, log = me.world(me.ask("--live=new", more=f" --save-mode=copy {own}"), size)
    if not run.check(old.is_file() and rs.whole(old) and got["seed"] == "77", f"the launcher made a world in Zenith's own folder: {got}"):
        raise real.Failed(log[-2500:])
    was, when = old.read_bytes(), old.stat().st_mtime
    log_file = me.dir / "combine.log"
    there = me.saves / "Zenith"
    until = time.time() + 420
    while True:  # (it moves nothing while any Factorio runs on this PC, another check's too)
        p = subprocess.run([run.godot, "--headless", "--audio-driver", "Dummy", "--quit-after", "4000", "--path", str(ROOT / "client"), "--log-file", str(log_file), "--", f"--server-data={(me.zenith / 'server-data').as_posix()}",
                            "--combine-saves=now", own, "--addons=off", "--update-check=off"], env=me.env, capture_output=True, stdin=subprocess.DEVNULL, creationflags=real.HIDDEN, timeout=240)
        said = " | ".join(x for x in log_file.read_text("utf-8", "replace").splitlines() if "combine" in x)[:400]
        if "Factorio is running" not in said or time.time() > until:
            break
        time.sleep(5)
    if not run.check((there / "Live.zip").is_file() and (there / "Live.zip").read_bytes() == was and not old.exists(), f"Zenith moved it, byte for byte ({p.returncode}): {said}"):
        raise real.Failed(log_file.read_text("utf-8", "replace")[-2500:])
    said = me.ask("--live=combined", f"--there={there.as_posix()}")
    run.check(said["listed"] == ["zenith|" + (there / "Live.zip").as_posix()], f"it is there once, as Zenith's: {said['listed']}")
    run.check(abs(said["played"] - when) < 3, f"played when its file was saved: {said['played'] - when:.0f} s off")
    run.check(not any(said["why"].values()), f"renamed, copied, backed up, restored, and the copy deleted: {said['why']}")
    run.check(sorted(f.name for f in there.iterdir()) == ["Live again.zip", "Live.zip"], f"what is there: {sorted(f.name for f in there.iterdir())}")
    run.check(all((there / n).read_bytes() == was for n in ("Live again.zip", "Live.zip")) and not list((me.zenith / "saves").glob("*.zip")), "all of it whole, and nothing in the old folder")
    run.check(any(m["to"].endswith("Live again.zip") for m in json.loads((me.zenith / "saves-moved.json").read_text("utf-8"))["moves"]), "Zenith's list has the new name")
    for name in ("Live again.zip", "Live.zip"):
        got, log = me.world(me.ask("--live=play", f"--save={(there / name).as_posix()}"), size)
        run.check(got["seed"] == "77", f"Factorio loads {name}: {got}")
        me.dont_save()


def main() -> int:
    sys.stdout.reconfigure(errors="replace")  # type: ignore[union-attr]
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--factorio")
    ap.add_argument("--port", type=int, default=52000)
    ap.add_argument("--keep", action="store_true")
    ap.add_argument("--only", choices=["new", "combined"])
    a = ap.parse_args()
    if not 1024 <= a.port <= 65400 or any(a.port <= last and a.port + 100 >= first for first, last in rs.TAKEN):
        ap.error("--port and the 100 after it must be clear of " + ", ".join(f"{x} to {y}" for x, y in rs.TAKEN))
    test_telemetry.refuse_if_locked()
    factorio, godot = scratch_server.find_factorio(pathlib.Path(a.factorio) if a.factorio else None), checks.godot_path()
    if not factorio or not godot:
        print("Not run: Factorio or Godot 4.8 ($GODOT) isn't there.")
        return rs.NOT_RUN
    top = pathlib.Path(tempfile.mkdtemp(prefix="zenith-worlds-live-"))
    run = rs.Run(a, top, factorio, godot)
    try:
        if a.only != "combined":
            go(run)
        if a.only != "new":
            combined(run)
    except (real.Failed, subprocess.TimeoutExpired, OSError, KeyError, IndexError, ValueError) as e:
        run.check(False, f"stopped: {e!r}")
    finally:
        run.close()
        time.sleep(1)
        if a.keep or run.failed:
            print(f"kept: {top}")
        else:
            safe_delete.remove_tree(top)
    print(f"{'Failed' if run.failed else 'Passed'}: {run.passed} of {run.passed + run.failed} checks of new worlds and their mods with the real Factorio.")
    return 1 if run.failed else 0


if __name__ == "__main__":
    sys.exit(main())
