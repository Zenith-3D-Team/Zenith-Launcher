"""Builds the launcher's downloads in launcher/out/: Zenith-Launcher-<version>-<platform>.zip, which launchers take when they
update themselves, and Zenith-Launcher-<platform>.zip, the same files in a folder without a number, for new players.

  python launcher/tools/package_launcher.py                       Windows
  python launcher/tools/package_launcher.py --platform supported  Windows and Linux
  python launcher/tools/package_launcher.py --platform all        the unsupported ones too
  python launcher/tools/package_launcher.py --plain <zip> ...     only the zip without a number, from a zip that is there

The Windows package needs the video player (launcher/player/build.bat makes it). Without it this stops, unless you give
--without-player: in that package videos open in the browser.

Exports with Godot 4.8 and its release templates (Editor, Manage Export Templates), adds the licences and a README, scans
the zip for private paths (tools/release/leak_scan.py; a hit deletes it) and prints its SHA-256. A zip that players of its
system couldn't use (problems()) is deleted too. The version is application/config/version in app/project.godot.
Publishing is docs/RELEASING.md, and never done from here.
"""

from __future__ import annotations

import argparse
import hashlib
import importlib.util
import pathlib
import re
import shutil
import struct
import sys
import tempfile
import zipfile

LAUNCHER = pathlib.Path(__file__).resolve().parents[1]
ROOT = LAUNCHER.parent
APP = LAUNCHER / "app"
OUT = LAUNCHER / "out"
# COPYRIGHT.txt of Godot's source (4.8): the parts of others in it and their licences. A new one comes with a new Godot.
GODOT_PARTS = ROOT / "tools/release/GODOT-COPYRIGHT.txt"
LICENCES = ["LICENSE.txt", "LOGO-LICENCE.txt", "CREDITS.md", "GODOT-LICENCE.txt", "GODOT-COPYRIGHT.txt"]  # in every package

# Beside us and in tools/ there are two check.py: this one is loaded by its path.
_spec = importlib.util.spec_from_file_location("launcher_check", LAUNCHER / "tools" / "check.py")
check = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(check)

# platform -> (preset in app/export_presets.cfg, the program's name). The names are those of Zenith's own downloads.
PLATFORMS = {
    "windows": ("Windows", "Zenith-Launcher.exe"),
    "linux": ("Linux", "Zenith-Launcher.x86_64"),
    "linux-arm64-unsupported": ("Linux ARM64 (unsupported)", "Zenith-Launcher.arm64"),
    "windows-arm64-unsupported": ("Windows ARM64 (unsupported)", "Zenith-Launcher.exe"),
    "macos-unsupported": ("macOS (unsupported)", "Zenith-Launcher.zip"),
}
SUPPORTED = ["windows", "linux"]
# Shows the videos of the News page; only in the Windows package. With it goes the licence of the part of WebView2's kit
# that is linked into it. launcher/player/build.bat makes both.
PLAYER = LAUNCHER / "player" / "bin" / "Zenith-Launcher-Player.exe"
PLAYER_LICENCE = PLAYER.parent / "WEBVIEW2-LICENCE.txt"
PLAYER_NOTE = "The player for videos, Zenith-Launcher-Player.exe, contains a part of Microsoft's WebView2 SDK (WEBVIEW2-LICENCE.txt).\n"

# Every other file of the package with its SHA-256: by it a launcher that updates itself knows which files beside it are its own,
# and checks the new ones (app/scripts/core/self_update.gd LIST and NAME). Launchers out there count on both.
LIST = "Zenith-Launcher-files.txt"
LISTED = re.compile(r"[A-Za-z0-9][A-Za-z0-9._-]{0,80}[A-Za-z0-9]")

# What a Linux must have at least, from the names of the functions that Godot's templates want of its C library. Players read
# it in docs/USER-GUIDE.md, so a newer Godot that wants more stops the build until this and the guide are changed.
GLIBC = (2, 34)
NOT_FOR_LINUX = {".exe", ".dll", ".bat", ".cmd", ".ps1", ".ico", ".lnk"}

README = """Zenith Launcher {version}

Installs, updates and starts Zenith, which plays your Factorio 2.1 in 3D. You need your own copy of Factorio.

1. Unpack this folder anywhere you like.
2. {start}
3. On the Play page, press "Install" (or "Update", if you have an older Zenith), then "Play".

The launcher's guide is in its Guide page, and here:
https://github.com/Zenith-3D-Team/Zenith-Launcher/blob/main/launcher/docs/USER-GUIDE.md
What it asks the internet for, and when: PRIVACY.md in the same place.

Zenith is made by its community. It isn't made or endorsed by Wube Software, and nothing of Factorio's is in it.

Licences
The launcher is free software under the GPL-3.0 (LICENSE.txt). Its source:
https://github.com/Zenith-3D-Team/Zenith-Launcher
Zenith's logo, its gear and the icon: (c) David (Vasillo), used with his permission and not under the GPL (LOGO-LICENCE.txt).
Made with Godot Engine (GODOT-LICENCE.txt), which contains parts by others (GODOT-COPYRIGHT.txt).
Who made what in Zenith and its launcher: CREDITS.md.
"""
START = {
    "windows": "Run Zenith-Launcher.exe. Windows may say it doesn't know the program, because it isn't signed: choose\n"
               "   \"More info\", then \"Run anyway\".",
    "linux": "Run {program}. If your files program only asks what to open it with, or nothing happens, it has lost\n"
             "   the right to be run: allow it in the file's properties, or in a terminal here: chmod +x {program}\n"
             "   It needs a system with glibc 2.34 or newer: Ubuntu 22.04, Debian 12, Fedora 35, SteamOS 3 or later.\n"
             "   Settings, Launcher puts it into your applications menu.",
    "macos": "Open Zenith Launcher.app. It isn't signed: allow it under System Settings, Privacy & Security.",
}
GODOT = """This program contains Godot Engine, https://godotengine.org/license

Copyright (c) 2014-present Godot Engine contributors (see AUTHORS.md in Godot's source).
Copyright (c) 2007-2014 Juan Linietsky, Ariel Manzur.

Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated
documentation files (the "Software"), to deal in the Software without restriction, including without limitation the
rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit
persons to whom the Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or substantial portions of the
Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE
WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR
OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

Godot's own third-party components and their licences: GODOT-COPYRIGHT.txt.
"""


# The launcher players get reads no settings from a file beside it: an override.cfg could put a script into it. The trials have to
# (update_trial.py, linux_trial.py), so they use a build of their own from the same source, which says everywhere what it is.
CLOSED = "config/disable_project_settings_override=true"
TRIAL = "config/trial_build=true"


def trial_app(to: pathlib.Path, version: str = "") -> pathlib.Path:
    """A copy of the project for a trial build, with another version if one is given."""
    shutil.copytree(APP, to)
    project = to / "project.godot"
    text = project.read_bytes().decode("utf-8")
    if text.count(CLOSED) != 1:
        sys.exit(f"app/project.godot hasn't got {CLOSED}")
    text = text.replace(CLOSED, TRIAL)
    if version:
        text = re.sub(r'(?m)^(config/version=")[\d.]+', rf"\g<1>{version}", text)
    project.write_bytes(text.encode("utf-8"))
    return to


def trial(godot: str, platform: str, work: pathlib.Path, to: pathlib.Path, higher: int = 0, with_player: bool = True) -> pathlib.Path:
    """Builds Zenith-Launcher-<version>-<platform>-trial.zip in `to`; `higher`: so many versions after this one, to update to."""
    if to.resolve() == OUT.resolve() or OUT.resolve() in to.resolve().parents:
        sys.exit(f"{OUT} is for what players get: name another folder for a trial build")
    first, last = version().rsplit(".", 1)
    v = f"{first}.{int(last) + higher}"
    app = trial_app(work / f"trial-app-{v}", v)
    code, said = check.run([godot, "--headless", "--audio-driver", "Dummy", "--path", str(app), "--log-file", str(work / "import.log"), "--import"], timeout=300)
    if code:
        sys.exit(said[-2500:])
    return package(godot, platform, work / f"trial-{v}", with_player, app, to)


def version() -> str:
    m = re.search(r'^config/version="(\d+(?:\.\d+)+)"', (APP / "project.godot").read_text(encoding="utf-8"), re.M)
    if not m:
        sys.exit("app/project.godot has no application/config/version")
    return m.group(1)


def export(godot: str, platform: str, folder: pathlib.Path, app: pathlib.Path) -> pathlib.Path:
    preset, program = PLATFORMS[platform]
    folder.mkdir(parents=True, exist_ok=True)
    out = folder / program
    code, said = check.run([godot, "--headless", "--audio-driver", "Dummy", "--path", str(app),
                            "--log-file", str(folder.parent / "export.godot.log"), "--export-release", preset, str(out)], timeout=600)
    if code != 0 or not out.is_file():
        hint = "Install Godot 4.8's export templates (Editor, Manage Export Templates) and run this again.\n" if "template" in said.lower() else ""
        sys.exit(f"the export for {platform} failed.\n{hint}{said[-2500:]}")
    return out


def scan(target: pathlib.Path) -> bool:
    code, said = check.run([sys.executable, str(ROOT / "tools/release/leak_scan.py"), str(target), "--local-paths"], timeout=300)
    print(said.strip())
    return code == 0


def scan_sources(work: pathlib.Path) -> bool:
    """The scripts are compressed inside the program, where the scan of the zip can't read them: scanned as they are."""
    copy = work / "sources"
    shutil.copytree(APP, copy, ignore=shutil.ignore_patterns(".godot", "tests"))
    return scan(copy)


def missing_licences(zip_file: pathlib.Path, wanted: list[str]) -> list[str]:
    """Those that aren't in the package, or are empty."""
    with zipfile.ZipFile(zip_file) as z:
        there = {i.filename.split("/", 1)[-1] for i in z.infolist() if i.file_size > 0}
    return [name for name in wanted if name not in there]


def glibc_of(program: bytes) -> tuple[int, ...]:
    """The newest version of Linux's C library whose functions it uses."""
    return max((tuple(int(n) for n in v.split(b".")) for v in re.findall(rb"\0GLIBC_(\d+(?:\.\d+)+)(?=\0)", program)), default=(0,))


def file_list(zip_file: pathlib.Path) -> bytes:
    with zipfile.ZipFile(zip_file) as z:
        lines = [f"{hashlib.sha256(z.read(i)).hexdigest()}  {i.filename.split('/', 1)[-1]}\n" for i in z.infolist() if not i.filename.endswith("/" + LIST)]
    return "".join(sorted(lines, key=lambda line: line[66:])).encode()


def problems(zip_file: pathlib.Path, platform: str) -> list[str]:
    """Why players of a supported system couldn't use the package: looked at in the zip itself, as they get it."""
    if platform not in SUPPORTED:
        return []
    linux = platform == "linux"
    out = []
    with zipfile.ZipFile(zip_file) as z:
        files = [i for i in z.infolist() if not i.is_dir()]
        if len({i.filename.split("/")[0] for i in files}) != 1 or any(i.filename.count("/") != 1 or "\\" in i.filename for i in files):
            out.append("its files aren't in one folder")
        lists = [z.read(i) for i in files if i.filename.endswith("/" + LIST)]
        if lists != [file_list(zip_file)]:
            out.append(f"{LIST} doesn't say what is in it, so older launchers couldn't update themselves to it")
        top = files[0].filename.split("/")[0]
        if zip_file.name.replace("-trial.zip", ".zip") != f"{top}-{platform}.zip" or not re.fullmatch(r"Zenith-Launcher-\d+\.\d+\.\d+", top):
            out.append(f"older launchers wouldn't take {zip_file.name} with the folder {top}")
        out += [f"older launchers wouldn't take a file named {i.filename}" for i in files if not LISTED.fullmatch(i.filename.split("/")[-1])]
        name = PLATFORMS[platform][1]
        program = next((i for i in files if i.filename.endswith("/" + name)), None)
        if program is None:
            return [*out, f"{name} isn't in it"]
        data = z.read(program)
        kind = struct.unpack_from("<4s", data)[0] == b"\x7fELF" and struct.unpack_from("<H", data, 18)[0] == 62 if linux else data[:2] == b"MZ"
        if not kind:
            out.append(f"{name} isn't a 64 bit program for {platform}")
        if data[-4:] != b"GDPC":  # how a pack at the end of a program ends
            out.append(f"{name} has no launcher in it, only Godot")
        if linux:
            for i in files:
                rights = i.external_attr >> 16 & 0o777
                if i.create_system != 3 or rights != (0o755 if i is program else 0o644):
                    out.append(f"{i.filename} has the rights {rights:o}")
                if pathlib.PurePosixPath(i.filename).suffix.lower() in NOT_FOR_LINUX:
                    out.append(f"{i.filename} is for Windows")
                if i is not program and b"\r" in z.read(i):
                    out.append(f"{i.filename} has Windows' line ends")
            if glibc_of(data) > GLIBC:
                out.append(f"it needs glibc {'.'.join(map(str, glibc_of(data)))}, and the guide says {'.'.join(map(str, GLIBC))}")
    return out


# The folder and the zip for new players: an update of the launcher leaves its folder's name, so a number in it would go stale.
# Launchers out there look for the numbered name only (releases.gd parse_launcher), so this zip is never taken for an update.
PLAIN = "Zenith-Launcher"
NUMBERED = re.compile(r"(Zenith-Launcher-\d+\.\d+\.\d+)-([a-z0-9-]+)\.zip")


def contents(zip_file: pathlib.Path) -> list[tuple]:
    """Everything of each member but its folder's name, to compare two packages."""
    with zipfile.ZipFile(zip_file) as z:
        return [(i.filename.split("/", 1)[1], i.date_time, i.create_system, i.external_attr, z.read(i)) for i in z.infolist()]


def plain(zip_file: pathlib.Path, to: pathlib.Path | None = None) -> pathlib.Path:
    """Zenith-Launcher-<platform>.zip in `to` (beside `zip_file`): the same files, rights included, in a folder "Zenith-Launcher"."""
    m = NUMBERED.fullmatch(zip_file.name)
    if not m:
        sys.exit(f"{zip_file.name} isn't named Zenith-Launcher-<version>-<platform>.zip")
    out = (to or zip_file.parent) / f"{PLAIN}-{m[2]}.zip"
    with zipfile.ZipFile(zip_file) as old:
        if any(not i.filename.startswith(m[1] + "/") for i in old.infolist()):
            sys.exit(f"not everything in {zip_file.name} is in the folder {m[1]}")
        with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as new:
            for i in old.infolist():
                data = old.read(i)
                i.filename = PLAIN + i.filename[len(m[1]):]
                new.writestr(i, data)
    if contents(out) != contents(zip_file):
        out.unlink()
        sys.exit(f"{out.name} didn't come out with the files of {zip_file.name}, so it was deleted")
    if not scan(out):
        out.unlink()
        sys.exit("the scan found something private in the zip, so it was deleted")
    return out


def package(godot: str, platform: str, work: pathlib.Path, with_player: bool = True, app: pathlib.Path | None = None,
            to: pathlib.Path | None = None) -> pathlib.Path:
    """`app` and `to`: a trial build's own (see trial())."""
    project = ((app or APP) / "project.godot").read_text(encoding="utf-8")
    v = re.search(r'^config/version="([\d.]+)"', project, re.M)[1] if app else version()
    if (CLOSED in project) == bool(app) or (TRIAL in project) != bool(app):
        sys.exit("the public build has to be closed for settings from outside, and only a trial build open")
    program = export(godot, platform, work / platform / "files", app or APP)
    top = f"Zenith-Launcher-{v}"
    to = to or OUT
    to.mkdir(parents=True, exist_ok=True)
    out = to / f"Zenith-Launcher-{v}-{platform}{'-trial' if app else ''}.zip"
    if not app:
        (to / f"{PLAIN}-{platform}.zip").unlink(missing_ok=True)
    start = START["windows" if platform.startswith("windows") else "macos" if platform.startswith("macos") else "linux"]
    readme = README.format(version=v + (" (TRIAL BUILD, for tests only)" if app else ""), start=start.format(program=program.name))
    player = platform == "windows" and with_player
    if player:
        if not PLAYER_LICENCE.is_file():
            sys.exit(f"{PLAYER_LICENCE.relative_to(ROOT).as_posix()} is missing: build the player again (launcher/player/build.bat)")
        shutil.copy2(PLAYER, program.parent / PLAYER.name)
        readme += PLAYER_NOTE
    texts = {
        "README.txt": readme.encode(),
        "LICENSE.txt": check.lf(ROOT / "LICENSE"),
        "LOGO-LICENCE.txt": check.lf(ROOT / "client/assets/branding/README.md"),
        "CREDITS.md": check.lf(ROOT / "CREDITS.md"),
        "GODOT-LICENCE.txt": GODOT.encode(),
        "GODOT-COPYRIGHT.txt": check.lf(GODOT_PARTS),
    }
    if player:
        texts[PLAYER_LICENCE.name] = check.lf(PLAYER_LICENCE)
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        if program.suffix == ".zip":  # Godot's own zip of the .app, with its permissions
            with zipfile.ZipFile(program) as bundle:
                for info in bundle.infolist():
                    data = bundle.read(info)
                    info.filename = f"{top}/{info.filename}"
                    z.writestr(info, data)
        else:
            for f in sorted(program.parent.iterdir()):
                info = zipfile.ZipInfo(f"{top}/{f.name}", (1980, 1, 1, 0, 0, 0))
                info.compress_type = zipfile.ZIP_DEFLATED
                info.create_system = 3  # Unix: Linux makes the program executable from these
                info.external_attr = (0o100755 if f == program else 0o100644) << 16
                z.writestr(info, f.read_bytes())
        for name, data in texts.items():
            info = zipfile.ZipInfo(f"{top}/{name}", (1980, 1, 1, 0, 0, 0))
            info.compress_type = zipfile.ZIP_DEFLATED
            info.create_system = 3
            info.external_attr = 0o100644 << 16
            z.writestr(info, data)
    if platform in SUPPORTED:
        data = file_list(out)
        with zipfile.ZipFile(out, "a", zipfile.ZIP_DEFLATED) as z:
            info = zipfile.ZipInfo(f"{top}/{LIST}", (1980, 1, 1, 0, 0, 0))
            info.compress_type = zipfile.ZIP_DEFLATED
            info.create_system = 3
            info.external_attr = 0o100644 << 16
            z.writestr(info, data)
    missing = missing_licences(out, LICENCES + ([PLAYER_LICENCE.name] if player else []))
    if missing:
        out.unlink()
        sys.exit(f"the package has no {', '.join(missing)}, so it was deleted")
    wrong = problems(out, platform)
    if wrong:
        out.unlink()
        sys.exit("players couldn't use the package, so it was deleted: " + "; ".join(wrong))
    if not scan(out):
        out.unlink()
        sys.exit("the scan found something private in the zip, so it was deleted")
    return out


def wrote(out: pathlib.Path) -> None:
    print(f"wrote {out.relative_to(ROOT).as_posix() if out.is_relative_to(ROOT) else out} ({out.stat().st_size / 1048576:.1f} MB)")
    print(f"SHA-256 {hashlib.sha256(out.read_bytes()).hexdigest()}")


def main() -> int:
    ap = argparse.ArgumentParser(description="Builds the launcher's download.")
    ap.add_argument("--platform", choices=[*PLATFORMS, "supported", "all"], default="windows")
    ap.add_argument("--godot", help="the Godot 4.8 editor to export with (default: $GODOT, else as tools/check.py finds it)")
    ap.add_argument("--without-player", action="store_true", help="leave the video player out of the Windows package: videos open in the browser")
    ap.add_argument("--trial", type=pathlib.Path, metavar="FOLDER", help="build for update_trial.py and linux_trial.py instead, into this folder: it reads an override.cfg. Never for players")
    ap.add_argument("--higher", action="store_true", help="with --trial: with the version after this one, for the update to it")
    ap.add_argument("--plain", type=pathlib.Path, nargs="+", metavar="ZIP", help="only make Zenith-Launcher-<platform>.zip from these zips (published ones too), beside each")
    args = ap.parse_args()
    if args.plain:
        for zip_file in args.plain:
            wrote(plain(zip_file.resolve()))
        return 0
    if args.higher and not args.trial:
        ap.error("--higher is for a trial build: raise the version in app/project.godot")
    which = {"supported": SUPPORTED, "all": list(PLATFORMS)}.get(args.platform, [args.platform])
    if "windows" in which and not args.without_player and not PLAYER.is_file():
        sys.exit(f"{PLAYER.relative_to(LAUNCHER.parent).as_posix()} is missing, so nothing was built: the Windows package would have no video player.\n"
                 "Build it (launcher/player/build.bat), or give --without-player if videos are to open in the browser.")
    godot = args.godot or check.godot_path()
    if not godot:
        sys.exit("Godot 4.8 wasn't found: set GODOT to its program")
    code, said = check.guide_check()
    if code:
        sys.exit(said)
    with tempfile.TemporaryDirectory(prefix="zenith-launcher-build-") as tmp:
        work = pathlib.Path(tmp)
        if not scan_sources(work):
            sys.exit("the scan found something private in launcher/app: nothing was built")
        for platform in which:
            out = trial(godot, platform, work / f"for-{platform}", args.trial, args.higher, not args.without_player) if args.trial \
                else package(godot, platform, work, not args.without_player)
            wrote(out)
            if not args.trial:
                wrote(plain(out))
    if args.trial:
        print("NOTE  this is a TRIAL build. It takes settings and scripts from a file beside it: never give it to a player.")
    if "windows" in which and args.without_player:
        print("NOTE  the Windows package was built WITHOUT the video player: in it, videos open in the browser. Don't publish it by mistake.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
