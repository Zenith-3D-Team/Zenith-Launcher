"""Makes launcher/app/data/addon-settings.json: the settings of the catalogue's add-ons, for a Zenith that doesn't write
them down itself (0.3.3 and earlier) and for an add-on that hasn't run yet.

  python launcher/tools/addon_settings.py --clones <folder>            make it again
  python launcher/tools/addon_settings.py --clones <folder> --check    only say whether it is up to date

<folder> holds clones of the add-ons' repositories, each under its name on GitHub (Zenith-Tooltips). Only their release
tags are read (v<the catalogue's version>), never the files as they stand. This repository's client is started with
them, without a window and with folders of its own, and writes the file (client/scripts/addons/addon_settings_file.gd);
it needs a client that has been imported once. Nothing is fetched from the network.

Run it when the catalogue gets a new version of an add-on (launcher/docs/RELEASING.md).
"""

from __future__ import annotations

import argparse
import io
import json
import os
import pathlib
import signal
import subprocess
import sys
import tempfile
import time
import zipfile

LAUNCHER = pathlib.Path(__file__).resolve().parents[1]
ROOT = LAUNCHER.parent
OUT = LAUNCHER / "app" / "data" / "addon-settings.json"
CATALOG = LAUNCHER / "app" / "data" / "catalog.json"
TIMEOUT = 240

sys.path.insert(0, str(ROOT / "tools"))


def released(clones: pathlib.Path, into: pathlib.Path) -> dict[str, pathlib.Path]:
    """Each of the catalogue's add-ons as its release tag has it, unpacked: {id: folder}."""
    out = {}
    for entry in json.loads(CATALOG.read_text(encoding="utf-8"))["addons"]:
        if entry.get("made_for"):
            continue  # only models: it has no program that could have settings
        version = entry["versions"][0]["version"]
        clone = clones / entry["source"].rstrip("/").rsplit("/", 1)[1]
        r = subprocess.run(["git", "-C", str(clone), "archive", "--format=zip", f"v{version}"], capture_output=True)
        if r.returncode != 0:
            sys.exit(f"{entry['id']} {version}: {clone} has no tag v{version}: {r.stderr.decode('utf-8', 'replace').strip()}")
        folder = into / entry["id"]
        with zipfile.ZipFile(io.BytesIO(r.stdout)) as z:
            z.extractall(folder)
        manifest = json.loads((folder / "addon.json").read_text(encoding="utf-8"))
        if (manifest["id"], manifest["version"]) != (entry["id"], version):
            sys.exit(f"{clone} v{version} is {manifest['id']} {manifest['version']}, not {entry['id']} {version}")
        out[entry["id"]] = folder
    return out


def stop(p: subprocess.Popen) -> None:
    """The client and what it started, nothing else."""
    if p.poll() is not None:
        return
    if os.name == "nt":
        subprocess.run(["taskkill", "/T", "/F", "/PID", str(p.pid)], capture_output=True, creationflags=subprocess.CREATE_NO_WINDOW)
    else:
        os.killpg(p.pid, signal.SIGKILL)
    p.wait(20)


def written_by_zenith(godot: str, folders: dict[str, pathlib.Path], scratch: pathlib.Path) -> str:
    """Starts the client's menu with the add-ons and takes the file once it has all of them."""
    env = dict(os.environ)
    for name in ("APPDATA", "LOCALAPPDATA", "ProgramData", "XDG_DATA_HOME", "XDG_CONFIG_HOME"):
        (scratch / name).mkdir()
        env[name] = str(scratch / name)
    log = scratch / "zenith.log"
    flags = {"creationflags": subprocess.CREATE_NO_WINDOW | subprocess.BELOW_NORMAL_PRIORITY_CLASS} if os.name == "nt" else {"start_new_session": True}
    with open(scratch / "out.txt", "wb") as said:
        p = subprocess.Popen([godot, "--headless", "--audio-driver", "Dummy", "--path", str(ROOT / "client"), "--log-file", str(log),
                              "--", "--addons=" + ",".join(f.as_posix() for f in folders.values())],
                             env=env, stdin=subprocess.DEVNULL, stdout=said, stderr=subprocess.STDOUT, **flags)
        try:
            end = time.monotonic() + TIMEOUT
            while time.monotonic() < end and p.poll() is None:
                time.sleep(0.5)
                for file in scratch.rglob("addon-settings.json"):
                    try:
                        text = file.read_text(encoding="utf-8")
                        if set(json.loads(text)["addons"]) >= set(folders):
                            return text
                    except (OSError, ValueError):
                        pass  # being put in its place
        finally:
            stop(p)
    tail = (scratch / "out.txt").read_text(encoding="utf-8", errors="replace").splitlines()
    sys.exit("Zenith didn't write down every add-on's settings. Its last words:\n" + "\n".join(tail[-40:]))


def main() -> int:
    ap = argparse.ArgumentParser(description="Makes the launcher's list of add-ons' settings.")
    ap.add_argument("--clones", type=pathlib.Path, required=True, help="the folder with clones of the add-ons' repositories")
    ap.add_argument("--check", action="store_true", help="change nothing; exit code 1 when the file isn't up to date")
    args = ap.parse_args()
    import check
    import safe_delete

    godot = check.godot_path()
    if godot is None:
        sys.exit("Godot 4.8 wasn't found: set GODOT to its program.")
    scratch = pathlib.Path(tempfile.mkdtemp(prefix="zenith-addon-settings-")).resolve()
    try:
        text = written_by_zenith(godot, released(args.clones, scratch / "addons"), scratch)
    finally:
        safe_delete.remove_tree(scratch)
    for name, entry in sorted(json.loads(text)["addons"].items()):
        print(f"{name} {entry['version']}: {len(entry['settings'])} settings{', and options of its own' if entry.get('more_options') else ''}")
    if OUT.is_file() and OUT.read_text(encoding="utf-8") == text:
        print("up to date")
        return 0
    if args.check:
        print(f"{OUT.relative_to(ROOT).as_posix()} isn't up to date")
        return 1
    OUT.write_text(text, encoding="utf-8", newline="\n")
    print(f"wrote {OUT.relative_to(ROOT).as_posix()}, {len(text)} characters")
    return 0


if __name__ == "__main__":
    sys.exit(main())
