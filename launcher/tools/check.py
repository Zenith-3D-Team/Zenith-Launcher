"""Every check of the launcher, the independent ones at the same time.

  python launcher/tools/check.py                    all checks; exit code 0 when all pass
  python launcher/tools/check.py --only reading     only those with "reading" in their name
  python launcher/tools/check.py --changed <files>  only those these files can change, comma-separated from the repository's root
                                                    (the repository's tools/check.py asks so for a change that isn't finished)
  python launcher/tools/check.py --shots <dir>      also a picture of every page, at four sizes, with sample releases
  python launcher/tools/check.py --sync-guide       copy docs/USER-GUIDE.md and PRIVACY.md into the app, make its pages from
                                                    docs/systems (tools/guide_pages.py) and stop
  python launcher/tools/check.py --sync-look        write app/data/zenith_look.json from the game's scripts and stop
  python launcher/tools/check.py --only whole --packs <dir>   the models of the packs in that folder too

Needs Godot 4.8 ($GODOT, else found as the repository's tools/check.py finds it). Nothing opens on the screen, and no
check touches the player's own Zenith or launcher files: each has its own scratch folder.
"""

from __future__ import annotations

import argparse
import concurrent.futures
import hashlib
import io
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile
import time
import zipfile
import zlib

LAUNCHER = pathlib.Path(__file__).resolve().parents[1]
ROOT = LAUNCHER.parent
APP = LAUNCHER / "app"
# The launcher's own documents, and their copies in the app, for its Guide page.
GUIDES = {LAUNCHER / "docs" / "USER-GUIDE.md": APP / "data" / "launcher-guide.md", LAUNCHER / "docs" / "PRIVACY.md": APP / "data" / "launcher-privacy.md"}
LOOK = APP / "data" / "zenith_look.json"
CLIENT = ROOT / "client"
WHOLE_PARTS = 8  # of the packs' models; more would mostly wait for Godot to start
TIMEOUT = 90 * float(os.environ.get("ZENITH_CHECK_PATIENCE", "1"))  # tools/linux_trial.py: a rented computer can be slow
# Tests that may take longer, in seconds (by the test's name).
LONGER = {"worlds_attack_test": 300}  # it really kills, renames and copies some hundred times
WINDOWS = os.name == "nt"
# An error doesn't fail a Godot run by itself: every kind Godot prints (core/io/logger.h), a failed signal call and a
# missing node among them.
ERROR_LINE = re.compile(r"^\s*(?:\w+ )?(?:ERROR|Parse Error): .*$", re.M)
# Errors that are no fault of the launcher: (pattern of the whole line, why). Name the reason, or fix the error.
EXPECTED: list[tuple[str, str]] = [
    (r"The process \d+ does not exist or is not a child of the calling process", "what Godot says on Linux and macOS of a process that isn't its own"),
    (r"ConfigFile parse error at .*/core_test/work/fresh/settings\.cfg:0: ", "a damaged settings file, which must stay as it is"),
    (r"ConfigFile parse error at .*/in_place_test/zenith/settings\.cfg:\d+: ", "the same, when a save is to be played"),
    (r"ConfigFile parse error at .*/community_test/zenith/settings\.cfg:6: ", "the same, for an add-on's switch"),
    (r"ConfigFile parse error at .*/removal_test/zenith/settings\.cfg:0: ", "the same, when the worlds are counted"),
    (r"Failed to open '.*/community_test/zenith/addons/good_1\.1\.0\.zip\.part'", "a folder stands where the add-on is written"),
    (r"Failed to open '.*/new_world_test/zenith/save-backups/.*\.zip\.part'", "a file stands where the folder of the backups is"),
    (r"Failed to open '.*/community_test/versions/0\.3\.3/models/rusty\.zip\.part'", "the same, for a model pack"),
]

sys.path.insert(0, str(ROOT / "tools"))


def godot_path() -> str | None:
    import check  # the repository's tools/check.py: this file is only ever run as a script

    return check.godot_path()


def run(cmd: list[str], timeout: float = TIMEOUT, env: dict[str, str] | None = None) -> tuple[int, str]:
    """No window, and below everything else the PC is doing."""
    flags = (subprocess.CREATE_NO_WINDOW | subprocess.BELOW_NORMAL_PRIORITY_CLASS) if os.name == "nt" else 0
    try:
        r = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True, encoding="utf-8", errors="replace",
                           timeout=timeout, stdin=subprocess.DEVNULL, creationflags=flags, env=env)
        return r.returncode, r.stdout + r.stderr
    except subprocess.TimeoutExpired as exc:
        out = exc.stdout if isinstance(exc.stdout, str) else (exc.stdout or b"").decode("utf-8", "replace")
        return 124, out + f"\nstopped: it took over {timeout:.0f} seconds"


def godot(exe: str, scratch: pathlib.Path, before: list[str], after: list[str], headless: bool = True, app: pathlib.Path = APP) -> tuple[int, str]:
    # A user:// of its own: two that draw and start at once on a new one both make its shader_cache, and Godot calls the
    # second one's try an error. It also keeps the runs out of the player's folders.
    user = scratch.resolve() / "user"
    user.mkdir(parents=True, exist_ok=True)
    names = ["APPDATA"] if WINDOWS else ["HOME", "XDG_DATA_HOME", "XDG_CONFIG_HOME", "XDG_CACHE_HOME"]
    code, out = run([exe, *(["--headless"] if headless else []), "--audio-driver", "Dummy", "--path", str(app),
                     "--log-file", str(scratch / "godot.log"), *before, "--", *after],
                    env={**os.environ, **dict.fromkeys(names, str(user))}, timeout=TIMEOUT * LONGER.get(scratch.name, 90) / 90)
    errors = [x for x in ERROR_LINE.findall(out) if not any(re.search(p, x) for p, _why in EXPECTED)]
    if code == 0 and errors:
        return 1, out + "\n" + told(out, errors)
    if code and not re.search(r"^FAIL|, [1-9]\d* failed", out, re.M):
        return code, out + f"\nFAIL  Godot ended with code {code}, and nothing in the output says why"
    return code, out


def told(out: str, errors: list[str]) -> str:
    """The error lines that make a run red, each with where it was. Those of EXPECTED look the same, so these come last, and
    every line begins with FAIL: main() shows the last ones with that word."""
    lines, says = out.splitlines(), [f"FAIL  {len(errors)} error line(s) in the output that no test expects:"]
    for error in list(dict.fromkeys(errors))[:8]:
        at = next((i for i, line in enumerate(lines) if line.strip() == error.strip()), None)
        says += [f"FAIL    {error.strip()}"] + [f"FAIL      {line.strip()}" for line in (lines[at + 1:at + 5] if at is not None else []) if re.match(r"\s*(at:|\[\d+\])", line)]
    return "\n".join(says)


# Run a second time as on a computer with four threads: there Godot holds work back that this one starts at once.
FEW_THREADS = ("cards_test", "end_test", "logs_test", "reading_test", "speed_test", "start_test")


def few_threads(exe: str, scratch: pathlib.Path, test: str) -> tuple[int, str]:
    """In a copy, because the number of threads is the project's."""
    app = scratch / "launcher/app"
    shutil.copytree(APP, app)
    for folder in ("launcher/docs", "docs/release-notes"):
        shutil.copytree(ROOT / folder, scratch / folder)
    for doc in [*ROOT.glob("*.md"), *ROOT.glob("docs/*.md")]:  # reading_test looks whether the guide's are there
        shutil.copy2(doc, scratch / doc.relative_to(ROOT))
    with (app / "project.godot").open("ab") as f:  # (an override.cfg isn't read: package_launcher.py CLOSED)
        f.write(b"\n[threading]\n\nworker_pool/max_threads=4\n")
    return godot(exe, scratch, ["-s", f"res://tests/{test}.gd"], profile(scratch), app=app)


def profile(scratch: pathlib.Path) -> list[str]:
    """The options that keep a run inside its scratch folder."""
    s = scratch.as_posix()
    return [f"--scratch={s}", f"--zenith-user-dir={s}/zenith", f"--pictures-dir={s}/pictures", f"--library-dir={s}/versions", f"--config={s}/launcher.cfg",
            f"--cache-dir={s}/cache", f"--python={sys.executable}"]  # video_player_test's stand-in is a Python script


def lf(path: pathlib.Path) -> bytes:
    return path.read_bytes().replace(b"\r\n", b"\n") if path.is_file() else b""


def imported() -> bool:
    """Whether Godot has made its own form of every asset; a new picture has none until --import."""
    made = [re.search(r'^path="res://(.+)"', f.read_text(encoding="utf-8"), re.M) for f in (APP / "assets").rglob("*.import")]
    return (APP / ".godot" / "global_script_class_cache.cfg").is_file() and all(m and (APP / m.group(1)).is_file() for m in made)


# Quick, or about every file: these run whatever changed.
ALWAYS = ("guide copy", "guide pages", "res:// names", "scripts parse", "tools/")


def app_reach() -> dict[str, set[str]]:
    """Each test of the app with the app's files it can load: those its scripts, scenes and lists name with res://, a name put
    together at run time (%s) as every file that fits, a folder as all that is in it, and what those name in turn."""
    files = {f.relative_to(APP).as_posix(): f for f in APP.rglob("*") if f.is_file() and ".godot" not in f.parts and f.suffix not in (".uid", ".import")}
    names: dict[str, set[str]] = {}
    for name, f in files.items():
        if f.suffix in (".gd", ".tscn", ".tres", ".json", ".cfg", ".gdshader", ".gdshaderinc"):
            said = {s.rstrip(".,;:`/") for s in re.findall(r"""res://([^"'\s)\]\[]+)""", f.read_text(encoding="utf-8"))} - {""}
            like = [re.compile(re.escape(s).replace("%s", "[^/]*") + "(/.*)?") for s in said]
            names[name] = {x for x in files if any(p.fullmatch(x) for p in like)}
    out = {}
    for test in (n for n in files if re.fullmatch(r"tests/\w+_test\.gd", n)):
        seen, todo = set(), [test]
        while todo:
            if (x := todo.pop()) not in seen:
                seen.add(x)
                todo += names.get(x, ())
        out[pathlib.PurePosixPath(test).stem] = seen
    return out


def reached(changed: list[str]) -> list[str] | None:
    """The checks (the beginnings of their names) that files from the repository's root can change; None: any of them."""
    out: set[str] = set(ALWAYS)
    reach = app_reach()
    for f in changed:
        part = f.removeprefix("launcher/")
        if part.startswith("app/") and part != "app/project.godot":
            name = part.removeprefix("app/").removesuffix(".import").removesuffix(".uid")
            if not (APP / name).exists():
                return None  # (gone: what still names it can't be told from here)
            out |= {test for test, files in reach.items() if name in files}
            if "whole_test" in out or name == "data/zenith_look.json":
                out.add("whole")
            if name in ("data/catalog.json", "scripts/core/catalog.gd", "scripts/core/content.gd"):  # (hub.py makes and checks the same)
                out.add("hub/")
        elif part.startswith("docs/"):  # (ease_test counts the documents the guide has)
            out |= {"reading_test", "ease_test"}
        elif part.startswith("player/"):
            out |= {"player/", "video_player_test"}
        elif part.startswith("hub/"):
            out.add("hub/")
        elif not part.endswith(".md"):
            return None
    return sorted(out)


def for_app(doc: pathlib.Path) -> bytes:
    """A document as the app has it: links to Zenith's documents open the app's own pages of them."""
    return lf(doc).replace(b"](https://github.com/Zenith-3D-Team/Zenith/blob/main/", b"](../../")


def guide_check() -> tuple[int, str]:
    old = [copy.name for doc, copy in GUIDES.items() if not copy.is_file() or for_app(doc) != lf(copy)]
    return (1, f"app/data: {', '.join(old)} isn't what launcher/docs has: run launcher/tools/check.py --sync-guide") if old else (0, "")


def names_check(app: pathlib.Path = APP) -> tuple[int, str]:
    """Every res:// name in the app with its letters as the file has them. Windows finds the file either way, a packed Linux
    launcher doesn't. A name put together at run time (%s) has to fit some file; one that is nowhere is left out, because the
    tests have made-up ones and catalog_key.pub isn't there yet."""
    files = {f.relative_to(app).as_posix() for f in app.rglob("*") if f.is_file() and ".godot" not in f.parts}
    small = {f.lower(): f for f in files}
    wrong = [f"{a} and {b} differ only in the size of their letters" for a in files if (b := small[a.lower()]) != a]
    count = 0
    for f in sorted(files):
        if not f.endswith((".gd", ".tscn", ".tres", ".cfg", ".godot", ".import", ".gdshader", ".json")):
            continue
        for said in re.findall(r"""res://([^"'\s)\]\[]+)""", (app / f).read_text(encoding="utf-8")):
            said = said.rstrip(".,;:`/")
            count += 1
            like = re.compile(re.escape(said).replace("%s", "[^/]*") + "(/.*)?")
            if said and not any(like.fullmatch(x) for x in files) and (is_there := [x for x in files if re.fullmatch(like.pattern, x, re.I)]):
                wrong.append(f"{f} has res://{said}, and the file is {min(is_there, key=len)}")
    return (1, "\n".join("FAIL  " + w for w in wrong)) if wrong or not count else (0, f"{count} passed, 0 failed")


def client_imported() -> bool:
    return (CLIENT / ".godot" / "global_script_class_cache.cfg").is_file() and (CLIENT / ".godot" / "imported").is_dir()


def game_key(exe: str, packs: pathlib.Path | None) -> str:
    """What the game says of its models depends on: its scripts, data and library, Godot, and the packs' files."""
    h = hashlib.sha256()
    for f in [LAUNCHER / "tools" / "zenith_models.gd", *sorted((CLIENT / "scripts").rglob("*.gd"))]:
        h.update(f.name.encode() + f.read_bytes())
    files = [pathlib.Path(exe), CLIENT / "project.godot", CLIENT / "tests" / "test_env.gd"]
    for folder in [CLIENT / "data", CLIENT / "addons", CLIENT / "native" / "bin", CLIENT / "assets" / "models" / "packs", *([packs] if packs else [])]:
        files += [f for f in sorted(folder.rglob("*")) if f.suffix not in (".uid", ".import") and f.is_file()]
    for f in files:
        s = f.stat()
        h.update(f"{f}|{s.st_size}|{s.st_mtime_ns}\n".encode())
    return h.hexdigest()[:24]


def game_says(exe: str, scratch: pathlib.Path, key: str, part: int, packs: pathlib.Path | None) -> tuple[pathlib.Path | None, str]:
    """What Zenith's own window shows of a part of the models (tools/zenith_models.gd), kept in the temp folder."""
    kept = pathlib.Path(tempfile.gettempdir()) / "zenith-launcher-whole" / f"{key}-{part}of{WHOLE_PARTS}.json"
    if kept.is_file():
        return kept, ""
    kept.parent.mkdir(exist_ok=True)
    for old in kept.parent.glob("*.json"):
        if time.time() - old.stat().st_mtime > 14 * 86400:
            old.unlink(missing_ok=True)
    fresh = scratch / f"game-{part}.json"
    code, out = run([exe, "--headless", "--audio-driver", "Dummy", "--path", str(CLIENT), "--log-file", str(scratch / f"game-{part}.log"),
                     "-s", str(LAUNCHER / "tools" / "zenith_models.gd"), "--", f"--out={fresh.as_posix()}", f"--part={part}/{WHOLE_PARTS}",
                     *([f"--models-dir={packs.as_posix()}"] if packs else [])], timeout=TIMEOUT * 3)
    try:
        json.loads(fresh.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return None, f"FAIL  the game's side wrote nothing (exit {code}), part {part}\n" + out[-1500:]
    os.replace(fresh, kept) if fresh.drive == kept.drive else kept.write_bytes(fresh.read_bytes())
    return kept, ""


def short(value: object) -> object:
    return round(value, 5) + 0.0 if isinstance(value, float) else {k: short(v) for k, v in value.items()} if isinstance(value, dict) \
        else [short(v) for v in value] if isinstance(value, list) else value


def look_text(look: dict) -> str:
    """Lists of numbers on one line each."""
    text = json.dumps(short(look), indent="\t", sort_keys=True)
    return re.sub(r"\[[^\[\]]*\]", lambda m: "[" + ", ".join(x.strip() for x in m.group(0)[1:-1].split(",")) + "]", text) + "\n"


def differs(ours: object, theirs: object) -> bool:
    if isinstance(theirs, (int, float)) and isinstance(ours, (int, float)):
        return abs(ours - theirs) > 1e-4
    if isinstance(theirs, dict) and isinstance(ours, dict):
        return ours.keys() != theirs.keys() or any(differs(ours[k], theirs[k]) for k in theirs)
    if isinstance(theirs, list) and isinstance(ours, list):
        return len(ours) != len(theirs) or any(map(differs, ours, theirs))
    return ours != theirs


def whole(exe: str, scratch: pathlib.Path, packs: pathlib.Path | None) -> tuple[int, str]:
    """Every model of the packs as the launcher shows it against the game's own window (tests/whole_test.gd)."""
    scratch.mkdir(parents=True, exist_ok=True)
    key = game_key(exe, packs)
    ours = json.loads(LOOK.read_text(encoding="utf-8")) if LOOK.is_file() else {}

    def part(i: int) -> tuple[int, int, str]:
        said, why = game_says(exe, scratch, key, i, packs)
        if said is None:
            return 0, 1, why
        game = json.loads(said.read_text(encoding="utf-8"))
        stale = [k for k in ("light", "turrets") if differs(ours.get(k), game[k])] if i == 0 else []
        stale += [f"arms of {n}" for n, arm in game["arms"].items() if differs(ours.get("arms", {}).get(n), arm)]
        code, out = godot(exe, scratch / f"part-{i}", ["-s", "res://tests/whole_test.gd"],
                          [f"--game={said.as_posix()}", f"--built-in={(CLIENT / 'assets/models/packs').as_posix()}",
                           *([f"--packs={packs.as_posix()}"] if packs else []), *profile(scratch / f"part-{i}")])
        count = re.search(r"^(\d+) passed, (\d+) failed", out, re.M)
        good, bad = (int(count.group(1)), int(count.group(2))) if count else (0, 1)
        if stale:
            out += f"\nFAIL  app/data/zenith_look.json isn't what the game has now ({', '.join(stale)}): run launcher/tools/check.py --sync-look"
        return good, max(bad, 1 if code else 0) + len(stale), out

    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
        done = list(pool.map(part, range(WHOLE_PARTS)))
    good, bad = sum(d[0] for d in done), sum(d[1] for d in done)
    return 1 if bad or not good else 0, "\n".join(d[2] for d in done if d[1]) + f"\n{good} passed, {bad} failed"


def sync_look(exe: str) -> int:
    with tempfile.TemporaryDirectory(prefix="zenith-launcher-look-") as t, concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
        key = game_key(exe, None)
        said = list(pool.map(lambda i: game_says(exe, pathlib.Path(t), key, i, None), range(WHOLE_PARTS)))
    if any(s[0] is None for s in said):
        print("\n".join(s[1] for s in said))
        return 1
    games = [json.loads(s[0].read_text(encoding="utf-8")) for s in said]
    look = {"light": games[0]["light"], "turrets": games[0]["turrets"], "arms": {k: v for g in games for k, v in g["arms"].items()}}
    LOOK.write_bytes(look_text(look).encode())
    print(f"wrote {LOOK.relative_to(ROOT).as_posix()}")
    return 0


def demo(scratch: pathlib.Path) -> None:
    """A made-up player for the pictures: one version with its documents, and GitHub's list of releases kept."""
    version = "0.3.3"
    folder = scratch / "versions" / version
    folder.mkdir(parents=True, exist_ok=True)
    (folder / ("Zenith.exe" if WINDOWS else "Zenith.x86_64")).write_bytes(b"")
    (folder / "BUILD.json").write_text(json.dumps({"version": version, "channel": "public"}), encoding="utf-8")
    for src, name in [("docs/USER-GUIDE.md", "USER-GUIDE.md"), ("docs/ADDONS.md", "ADDONS.md"), ("docs/MODELLERS.md", "MODELLERS.md"),
                      ("docs/MODEL-PACK-STANDARD.md", "MODEL-PACK-STANDARD.md"), ("docs/MODEL-PACK-ENTITIES.md", "MODEL-PACK-ENTITIES.md"),
                      ("CREDITS.md", "CREDITS.md"), ("LICENSING.md", "LICENSING.md")]:
        (folder / name).write_bytes((ROOT / src).read_bytes())
    (scratch / "launcher.cfg").write_text('[network]\n\nmode="manual"\n', encoding="utf-8")
    demo_logs(scratch, version)
    demo_captures(scratch)
    source = (APP / "scripts/core/releases.gd")
    url = re.search(r'^const URL := "([^"]+)"', source.read_text(encoding="utf-8"), re.M) if source.is_file() else None
    if not url:
        return
    releases = []
    system = "windows" if WINDOWS else "linux"
    for day, notes in enumerate(sorted((ROOT / "docs/release-notes").glob("*.md"), key=lambda p: [int(n) for n in p.stem.split(".")])):
        tag = notes.stem
        releases.append({"tag_name": "v" + tag, "name": "Zenith " + tag, "body": notes.read_text(encoding="utf-8"), "draft": False,
                         "prerelease": False, "published_at": "2026-01-%02dT12:00:00Z" % (day + 1),
                         "html_url": "https://github.com/Zenith-3D-Team/Zenith/releases/tag/v" + tag,
                         "assets": [{"name": f"Zenith-{tag}-{system}.zip", "size": 949755109, "digest": "sha256:" + "0" * 64,
                                     "browser_download_url": f"https://github.com/Zenith-3D-Team/Zenith/releases/download/v{tag}/Zenith-{tag}-{system}.zip"}]})
    kept = scratch / "cache" / "http"
    kept.mkdir(parents=True, exist_ok=True)
    (kept / hashlib.sha256(url.group(1).encode()).hexdigest()[:32]).write_text(json.dumps(releases[::-1]), encoding="utf-8")
    demo_models(kept)
    demo_videos(kept)


def demo_models(kept: pathlib.Path) -> None:
    """GitHub's answer about the models for mods: every pack of the catalogue but the last is out."""
    source = (APP / "scripts/core/mod_models.gd").read_text(encoding="utf-8")
    repo = re.search(r'^const REPO := "([^"]+)"', source, re.M).group(1)
    page = f"https://github.com/{repo}/releases/"
    ids = [f.stem for f in sorted((LAUNCHER / "hub/entries/addons").glob("*.json")) if "made_for" in json.loads(f.read_text(encoding="utf-8"))]
    assets = [{"name": f"{i}_0.2.0.zip", "size": 5_900_000 + 2_345_678 * n, "digest": "sha256:" + "0" * 64,
               "browser_download_url": f"{page}download/v1/{i}_0.2.0.zip"} for n, i in enumerate(ids[:-1])]
    answer = [{"tag_name": "v1", "draft": False, "prerelease": False, "published_at": "2026-01-20T12:00:00Z", "html_url": page + "tag/v1", "assets": assets}]
    url = f"https://api.github.com/repos/{repo}/releases?per_page=10"
    (kept / hashlib.sha256(url.encode()).hexdigest()[:32]).write_text(json.dumps(answer), encoding="utf-8")


def demo_logs(scratch: pathlib.Path, version: str) -> None:
    """Made-up logs with what real ones have: errors with their stack, a line that repeats by the dozen, and a private address."""
    logs, server = scratch / "zenith/logs", scratch / "zenith/server-data"
    logs.mkdir(parents=True, exist_ok=True)
    server.mkdir(parents=True, exist_ok=True)
    start = ["Godot Engine v4.8.stable - https://godotengine.org", "D3D12 12_0 - Forward+ - Using Device #0: NVIDIA - NVIDIA GeForce GTX 1070", "",
             "Zenith " + version, "Native library: loaded", "WARNING: The separate rendering thread feature is experimental.", "   at: Main::setup2 (main/main.cpp:3565)",
             "[models] packs applied: Zenith, Placeholders, Factorio", "Factorio data: C:/Games/Factorio/data", "menu: connecting to 203.0.113.7:34200 from UDP 34201"]
    models = ["[models] %s: an arm rig, shoulder (0.%d, 0.41, -0.10), elbow (-0.02, 0.63, -0.%d)" % (name, 12 + i, 30 + i) for i, name in
              enumerate(["burner-inserter", "inserter", "long-handed-inserter", "fast-inserter", "bulk-inserter", "stack-inserter"])]
    belts = ["[belt-v2] lines %d (lanes 162; v1 lanes 0), reads compared %d, same 99.%d%%, corrections: port 0, shift %d" % (256 + i % 3, 4100 + i * 37, i % 90, i % 4) for i in range(94)]
    error = ['ERROR: Condition "p_image.is_null() || p_image->is_empty()" is true.', "   at: _texture_2d_update (servers/rendering/renderer_rd/storage_rd/texture_storage.cpp:1482)",
             "   GDScript backtrace (most recent call first):", "       [0] run (res://scripts/net/bridge.gd:612)", "       [1] _process (res://scripts/net/bridge.gd:240)"]
    wrong = ["SCRIPT ERROR: Invalid access to property or key 'station' on a base object of type 'Nil'.", "   at: _draw_track (res://scripts/world/rails.gd:318)",
             "   GDScript backtrace (most recent call first):", "       [0] _draw_track (res://scripts/world/rails.gd:318)"]
    rest = ["menu: in the game (203.0.113.7:34200, 81 chunks, 2 s after ready)", "[governor] 14.2 s: step 1 -> 2 of 6 (updates slowed to level 0 -> 1): game at 52.1 UPS for 3 s",
            "[governor] 31.8 s: step 2 -> 1 of 6 (updates slowed to level 1 -> 0): back at 60 for 10 s"]
    (logs / "godot.log").write_text("\n".join(start + models + belts[:40] + error + rest + belts[40:] + wrong + ["[world] saved after 412 s", "quit: 0"]) + "\n", encoding="utf-8")
    (logs / "godot2026-01-03T20.14.09.log").write_text("\n".join(start + models + belts[:9] + ["quit: 0"]) + "\n", encoding="utf-8")
    (logs / "godot2026-01-02T18.30.51.log").write_text("\n".join(start + error + ["quit: 0"]) + "\n", encoding="utf-8")
    (logs / "godot2026-01-02T17.02.40.log").write_text("\n".join(start) + "\n", encoding="utf-8")
    for name, day in (("current", 3), ("previous", 2)):
        (server / f"factorio-{name}.log").write_text("\n".join([
            f"   0.001 2026-01-0{day} 18:31:02; Factorio 2.1.28 (build 88205, win64, steam, space-age)", "   0.002 Operating system: Windows 11", "   0.463 Info ModManager.cpp:280: Found the mod factorio-3d-bridge",
            *["   %.3f Loading mod %s 2.1.28 (data.lua)" % (0.7 + i / 50, mod) for i, mod in enumerate(["core", "base", "elevated-rails", "quality", "space-age", "factorio-3d-bridge"])],
            "   4.118 Warning ServerMultiplayerManager.cpp:120: The map has no players yet", "  12.904 Info AppManager.cpp:330: Saving finished"]) + "\n", encoding="utf-8")


def demo_videos(kept: pathlib.Path) -> None:
    """Made-up pictures for the first videos of the shipped list, as YouTube sends them; without Pillow they stay dark."""
    videos = APP / "data/videos.json"
    try:
        from PIL import Image
    except ImportError:
        return
    if not videos.is_file():
        return
    colours = [(196, 110, 40), (60, 110, 80), (70, 90, 140), (130, 60, 60)]
    for i, video in enumerate(json.loads(videos.read_text(encoding="utf-8"))["videos"][:8]):
        picture = Image.new("RGB", (480, 360))
        picture.paste(Image.linear_gradient("L").resize((480, 270)).convert("RGB"), (0, 45))
        picture.paste(colours[i % 4], (0, 180, 480, 315))
        address = f"https://i.ytimg.com/vi/{video['id']}/hqdefault.jpg"
        picture.save(kept / hashlib.sha256(address.encode()).hexdigest()[:32], "JPEG")


def demo_captures(scratch: pathlib.Path) -> None:
    """Made-up screenshots and recordings (numbered pictures); none without Pillow."""
    try:
        from PIL import Image, ImageDraw
    except ImportError:
        return

    def picture(size: tuple[int, int], tone: int, step: int) -> Image.Image:
        sky, ground = [((58, 84, 116), (92, 78, 52)), ((150, 104, 70), (70, 58, 44)), ((26, 32, 52), (44, 48, 40)), ((96, 128, 134), (74, 92, 56))][tone % 4]
        img = Image.new("RGB", size, sky)
        d, u = ImageDraw.Draw(img), size[1] / 36
        d.rectangle((0, 20 * u, *size), fill=ground)
        for i in range(9):
            x = (i * 9 + tone * 3) * u
            d.rectangle((x, (13 + i * 5 % 6) * u, x + 6 * u, 24 * u), fill=tuple(c // 2 + 12 * (i % 3) for c in sky))
        d.rectangle((0, 27 * u, size[0], 29 * u), fill=(60, 58, 56))
        for i in range(12):
            x = (i * 6 + step * 0.7) % 70 * u
            d.rectangle((x, 27.4 * u, x + 1.4 * u, 28.6 * u), fill=(196, 122, 62))
        return img

    now = time.time()
    shots = scratch / "pictures/Zenith"
    shots.mkdir(parents=True, exist_ok=True)
    for i, size in enumerate([(1920, 1080), (3840, 2160), (1920, 1080), (2560, 1080), (1280, 960), (1920, 1080), (1920, 1080), (1920, 1080), (1920, 1080), (1920, 1080)]):
        file = shots / f"zenith-{10 - i}.png"
        picture(size, i, i * 4).save(file)
        os.utime(file, (now - i * 50000 - 3000,) * 2)
    for ago, world, frames in ((20000, "First steps", 45), (130000, "A megabase with a name that is far too long for one line", 90)):
        folder = scratch / "zenith/addons-data/cinematic-camera/recordings" / world / time.strftime("%Y-%m-%d_%H-%M-%S", time.localtime(now - ago))
        folder.mkdir(parents=True, exist_ok=True)
        for n in range(frames):
            picture((1280, 720), len(world), n).save(folder / f"frame_{n + 1:06d}.jpg")


def demo_worlds(scratch: pathlib.Path) -> None:
    """Made-up saves, several of most worlds: Zenith's, and Factorio's in the run's own APPDATA or home folder. Factorio's have a
    picture when Pillow is there, and of one world there is what Zenith notes of it."""
    try:
        from PIL import Image, ImageDraw
    except ImportError:
        Image = None

    def picture(tone: int) -> bytes:
        img = Image.new("RGB", (256, 256), [(92, 78, 52), (70, 88, 54), (120, 84, 60), (62, 66, 78), (104, 96, 72)][tone % 5])
        d = ImageDraw.Draw(img)
        for i in range(60):
            x, y, side = (i * 37 + tone * 53) % 250, (i * 61 + tone * 29) % 250, 6 + i * 7 % 18
            d.rectangle((x, y, x + side, y + side // 2 + 4), fill=[(150, 104, 62), (84, 92, 100), (60, 104, 128), (128, 128, 120)][i % 4])
        for i in range(5):
            d.line((0, i * 50 + tone * 7, 256, i * 50 + tone * 7), fill=(196, 160, 84), width=2)
        out = io.BytesIO()
        img.save(out, "JPEG")
        return out.getvalue()

    now = time.time()
    # (world, its saves with how many hours old they are)
    zenith = [("First steps", {"First steps": 11, "_autosave1": 9, "_autosave2": 10}), ("Rail world", {"Rail world": 60}),
              ("Long", {"A megabase with a name that is far too long for one line": 200, "_autosave3": 230})]
    factorio = [("Space age", {"Space age": 27, "_autosave1": 5, "_autosave2": 6, "_autosave3": 7, "Before Vulcanus": 400, "Rocket launched": 700, "Red science": 1500}),
                ("Rail world", {"Rail world, new station": 90, "Rail world": 160}), ("Main bus", {f"Main bus {i}": 300 + i * 26 for i in range(23)}), ("Death world", {"Death world": 1100}),
                ("Lakes", {"_autosave4": 1300, "_autosave5": 1301}), ("Speedrun", {"Speedrun practice": 1700}), ("Old", {"The very first factory": 9000, "Old factory": 9500})]
    for folder, worlds, pictures in ((scratch / "zenith/saves", zenith, False), (scratch / ("user/Factorio/saves" if WINDOWS else "user/.factorio/saves"), factorio, Image is not None)):
        folder.mkdir(parents=True, exist_ok=True)
        for i, (world, saves) in enumerate(worlds):
            for name, hours in saves.items():
                file = folder / (name + ".zip")
                with zipfile.ZipFile(file, "w", zipfile.ZIP_DEFLATED, compresslevel=1) as z:
                    z.writestr(name + "/level-init.dat", world)
                    z.writestr(name + "/level.dat0", b"0123456789abcdef" * 1024 * (64 * (i + 1) + max(0, 300 - hours)))
                    if pictures:
                        z.writestr(name + "/preview.jpg", picture(i + hours))
                os.utime(file, (now - hours * 3600,) * 2)
    mark = f"{zlib.crc32(b'Space age'):08x}"
    noted = {"format": 1, "id": mark, "ticks": 60 * 148800, "zenith_seconds": 45000, "planets": ["nauvis", "vulcanus", "gleba"], "platforms": 3, "rockets": 1234,
             "research": {"done": 142, "total": 197}, "current": "rocket-fuel", "science": {"done": [p + "-science-pack" for p in ("automation", "logistic", "chemical", "space", "metallurgic")],
             "all": [p + "-science-pack" for p in ("automation", "logistic", "military", "chemical", "production", "utility", "space", "metallurgic", "electromagnetic", "agricultural", "cryogenic", "promethium")]}, "mods": [{"name": "flib", "version": "0.16.2"}], "factorio": "2.1.30", "written": int(now - 5 * 3600)}
    (scratch / "zenith/world-facts").mkdir(parents=True, exist_ok=True)
    (scratch / "zenith/world-facts" / (mark + ".json")).write_text(json.dumps(noted), encoding="utf-8")


def shots(exe: str, out: pathlib.Path, scratch: pathlib.Path, pages: str) -> tuple[int, str]:
    """Off the screen, never focused (tests/shots.gd). First without a world, then the pages that show them again."""
    demo(scratch)
    text = ""
    runs = [("1280x800", "1280x800", "1", pages), ("960x620", "960x620", "1", pages)]
    if not pages:
        runs += [("1280x800-worlds", "1280x800", "1", "play,worlds"), ("960x620-worlds", "960x620", "1", "play,worlds")]
    runs += [("1920x1080-worlds", "1920x1080", "1", pages), ("1920x1080-150-worlds", "1920x1080", "1.5", pages)]
    for name, size, scale, only in runs:
        if name.endswith("-worlds"):
            demo_worlds(scratch)
        code, said = godot(exe, scratch, ["--position", "-6000,-6000", "res://tests/shots.tscn"],
                           [f"--shots={(out.resolve() / name).as_posix()}", f"--shot-size={size}", f"--shot-scale={scale}", "--offline",
                            *([f"--shot-pages={only}"] if only else []), *profile(scratch)], headless=False)
        text += said
        if code != 0:
            return code, text
    return 0, text


def guide_shots(exe: str, out: pathlib.Path, scratch: pathlib.Path, size: str, scale: str) -> tuple[int, str]:
    """Every page of the Guide from top to bottom, folded parts open; fails when something is wider than its page (tests/guide_shots.gd)."""
    demo(scratch)
    return godot(exe, scratch, ["--position", "-6000,-6000", "res://tests/guide_shots.tscn"],
                 [f"--shots={(out.resolve() / (f'guide-{size}' + (f'-{scale}' if scale != '1' else ''))).as_posix()}", f"--shot-size={size}", f"--shot-scale={scale}",
                  "--folds", "--guide-search=view distance", "--offline", *profile(scratch)], headless=False)


def community_shots(exe: str, out: pathlib.Path, scratch: pathlib.Path, size: str) -> tuple[int, str]:
    """The Add-ons and Model packs pages' other states, with made-up ones (tests/community_shots.gd)."""
    demo(scratch)
    return godot(exe, scratch, ["--position", "-6000,-6000", "res://tests/community_shots.tscn"],
                 [f"--shots={(out.resolve() / ('community-' + size)).as_posix()}", f"--shot-size={size}", "--offline", *profile(scratch)],
                 headless=False)


def dialog_shots(exe: str, out: pathlib.Path, scratch: pathlib.Path, size: str, scale: str, new: bool) -> tuple[int, str]:
    """The questions, warnings and states the others don't reach; `new`: as somebody without Zenith sees them (tests/dialog_shots.gd)."""
    demo(scratch)
    if new:
        for folder in ("versions", "zenith", "pictures"):
            shutil.rmtree(scratch / folder, ignore_errors=True)
    else:
        demo_worlds(scratch)
    return godot(exe, scratch, ["--position", "-6000,-6000", "res://tests/dialog_shots.tscn"],
                 [f"--shots={(out.resolve() / f'dialogs-{size}-{scale}').as_posix()}", f"--shot-size={size}", f"--shot-scale={scale}", "--offline",
                  *(["--shot-new"] if new else []), *profile(scratch)], headless=False)


def main() -> int:
    ap = argparse.ArgumentParser(description="Every check of the launcher.")
    ap.add_argument("--only", default="", help="only the checks with this, or one of these with commas between, in their name")
    ap.add_argument("--changed", default="", help="only the checks these files can change, comma-separated paths from the repository's root")
    ap.add_argument("--shots", type=pathlib.Path, help="also make pictures of the pages into this folder")
    ap.add_argument("--shot-pages", default="", help="with --shots: only these pages, comma separated")
    ap.add_argument("--sync-guide", action="store_true", help="copy docs/USER-GUIDE.md and PRIVACY.md into the app, make its pages from docs/systems, and stop")
    ap.add_argument("--packs", type=pathlib.Path, help="a folder of model packs for the check \"whole\", besides Zenith's own")
    ap.add_argument("--sync-look", action="store_true", help="write app/data/zenith_look.json from the game's scripts and stop")
    args = ap.parse_args()
    if args.sync_guide:
        for doc, copy in GUIDES.items():
            copy.write_bytes(for_app(doc))
            print(f"wrote {copy.relative_to(ROOT).as_posix()}")
        import guide_pages

        return guide_pages.write()

    if args.sync_look:
        exe = godot_path()
        if exe is None or not client_imported():
            print("--sync-look needs Godot 4.8 ($GODOT) and the client imported (godot --headless --path client --import)")
            return 1
        return sync_look(exe)

    only = [o.strip() for o in args.only.split(",") if o.strip()] or [""]
    started = time.monotonic()
    scratch = pathlib.Path(tempfile.mkdtemp(prefix="zenith-launcher-check-"))
    exe = godot_path()
    import guide_pages

    checks: dict[str, object] = {"guide copy": guide_check, "guide pages": guide_pages.check, "res:// names": names_check,
                                 "tools/test_tools.py": lambda: run([sys.executable, str(LAUNCHER / "tools" / "test_tools.py")])}
    hub = LAUNCHER / "hub" / "test_hub.py"
    if os.name == "nt" and (LAUNCHER / "player/bin/Zenith-Launcher-Player.exe").is_file():
        checks["player/test_player.py"] = lambda: run([sys.executable, str(LAUNCHER / "player/test_player.py")])
    if hub.is_file():
        checks["tools/test_trial.py"] = lambda: run([sys.executable, str(LAUNCHER / "tools/test_trial.py")])
        checks["tools/test_window_case.py"] = lambda: run([sys.executable, str(LAUNCHER / "tools/test_window_case.py")])
        checks["tools/test_package.py"] = lambda: run([sys.executable, str(LAUNCHER / "tools/test_package.py")])
        checks["hub/test_hub.py"] = lambda: run([sys.executable, str(hub)], env={**os.environ, **({"GODOT": exe, "ZENITH_GODOT": exe} if exe else {})})
    failed = 0
    if exe is None:
        print("FAIL  Godot 4.8 wasn't found: set GODOT to its program. Its checks were NOT run.")
        failed += 1
    else:
        if not imported():
            code, out = godot(exe, scratch / "import", ["--import"], [])
            if code != 0:
                print("FAIL  import\n" + out[-3000:])
                return 1
        if client_imported():
            checks["whole"] = lambda: whole(exe, scratch / "whole", args.packs.resolve() if args.packs else None)
        elif any(o in "whole" for o in only):
            print("skip  whole: NOT RUN, the client isn't imported (godot --headless --path client --import)", flush=True)
        checks["scripts parse"] = lambda: godot(exe, scratch / "parse", ["-s", "res://tests/parse_scripts.gd"], profile(scratch / "parse"))
        for test in sorted((APP / "tests").glob("*_test.gd")):
            checks[test.stem] = lambda t=test: godot(exe, scratch / t.stem, ["-s", "res://tests/" + t.name], profile(scratch / t.stem))
            if test.stem in FEW_THREADS:
                name = f"{test.stem}, four threads"
                checks[name] = lambda t=test, n=name: few_threads(exe, scratch / n, t.stem)
        if args.shots:
            checks["shots"] = lambda: shots(exe, args.shots, scratch / "shots", args.shot_pages)
            if not args.shot_pages:
                for size in ("1280x800", "960x620"):
                    checks[f"shots, add-ons and packs {size}"] = lambda s=size: community_shots(exe, args.shots, scratch / ("community-" + s), s)
                for size, scale, new in [(*s, n) for s in (("1280x800", "1"), ("960x620", "1"), ("3840x2160", "2")) for n in (False, True)]:
                    checks[f"shots, {'a new player' if new else 'questions'} {size}"] = \
                        lambda s=size, x=scale, n=new: dialog_shots(exe, args.shots, scratch / f"dialogs-{s}-{n}", s, x, n)
                for size, scale in (("1920x1080", "1"), ("1920x1080", "1.5"), ("960x620", "1"), ("1440x930", "1.5")):
                    checks[f"shots, the guide {size} at {scale}"] = lambda s=size, x=scale: guide_shots(exe, args.shots, scratch / f"guide-{s}-{x}", s, x)
    checks = {name: fn for name, fn in checks.items() if any(o in name for o in only) or (name.startswith("shots") and args.shots)}
    if args.changed and (some := reached(args.changed.split(","))) is not None:
        left = [name for name in checks if not name.startswith(tuple(some)) and not name.startswith("shots")]
        checks = {name: fn for name, fn in checks.items() if name not in left}
        print(f"{len(checks)} checks for what changed; not run: {', '.join(left) or 'none'}", flush=True)
    if not checks and not failed:
        print(f"FAIL  no check has {args.only} in its name")
        failed += 1

    def timed(fn) -> tuple[int, str, float]:
        at = time.monotonic()
        code, out = fn()
        return code, out, time.monotonic() - at

    # (Not more: several of the tests measure times, and with eight at once some of those failed.)
    with concurrent.futures.ThreadPoolExecutor(max_workers=min(4, os.cpu_count() or 1)) as pool:
        jobs = {pool.submit(timed, fn): name for name, fn in checks.items()}
        for job in concurrent.futures.as_completed(jobs):
            code, out, took = job.result()
            count = re.findall(r"^\d+ passed, \d+ failed.*$", out, re.M)
            print(f"{'ok  ' if code == 0 else 'FAIL'}  {jobs[job]}  {took:.1f} s{'  ' + count[-1] if count else ''}", flush=True)
            if code != 0:
                failed += 1
                lines = out.strip().splitlines()
                shown = [x for x in lines if re.search(r"FAIL|ERROR|Error|Traceback", x)]
                print("\n".join("      " + x for x in (shown or lines)[-40:]))
    if failed == 0:
        import safe_delete

        safe_delete.remove_tree(scratch)
    else:
        print(f"logs: {scratch}")
    import leftovers

    if gone := leftovers.tidy():
        print(f"{gone} folders of earlier runs that were stopped taken away")
    print(f"{'all passed' if failed == 0 else str(failed) + ' failed'} in {time.monotonic() - started:.0f} s")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
