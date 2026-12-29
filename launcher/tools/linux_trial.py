"""The packed launcher on a real Linux, from its first start to playing a world, with a short report at the end.

  python3 launcher/tools/linux_trial.py --setup            on a clean Ubuntu 24.04, also without a screen or graphics card
  python3 launcher/tools/linux_trial.py --screen           on the desktop somebody is logged in to: windows open on it
  python launcher/tools/linux_trial.py --kit <file.zip>    on the PC with the repository: one file with all this needs. There:
                                                           python3 -m zipfile -e <file.zip> . && python3 zenith/launcher/tools/linux_trial.py --setup

It runs the launcher's checks, lets the launcher update itself (update_trial.py), starts the program out of the Linux package, then presses the buttons of a trial build of the same source (app/tests/linux_trial.gd):
a picture of every page at two sizes, Factorio found in a pretended Steam library, the older version installed from GitHub,
the update to the newest, a new world played and closed, a bug report, the older version removed. Every step is reported as
passed, failed or NOT RUN. Report, pictures and logs are in --out.

--setup installs the packages of PACKAGES with apt (sudo where it isn't root) and gets Godot 4.8 for the checks. About 2.5 GB
are downloaded: Zenith twice, Factorio's free headless build, Godot. In a checkout without launcher/out/ the package is built
there first, for which --setup gets Godot's export templates too (over 1 GB more). The launcher knows no proxy: where there is
only one (HTTPS_PROXY), this script fetches Zenith and gives it to the launcher on this computer. --downloads <folder> takes what is there already
(Zenith-<version>-linux.zip, factorio-headless*.tar.xz) in its place. All programs get folders of their own under --out/work,
with spaces and an umlaut in their names; nothing else is written.
"""

from __future__ import annotations

import argparse
import ctypes
import hashlib
import http.server
import json
import os
import pathlib
import platform
import re
import shutil
import signal
import struct
import subprocess
import sys
import tarfile
import threading
import time
import urllib.request
import zipfile
import zlib

TRIALS = "launcher/trial"  # in the kit: trial builds of the launcher (package_launcher.py --trial), one with this version and one with a higher
LAUNCHER = pathlib.Path(__file__).resolve().parents[1]
ROOT = LAUNCHER.parent
sys.path.insert(0, str(ROOT / "tools"))
import safe_delete  # noqa: E402

DRIVER = LAUNCHER / "app" / "tests" / "linux_trial.gd"
LINUX = sys.platform.startswith("linux")
PROGRAM = "Zenith-Launcher.x86_64" if LINUX else "Zenith-Launcher.exe"
RELEASES = "https://api.github.com/repos/Zenith-3D-Team/Zenith/releases?per_page=30"
GODOT = "https://github.com/godotengine/godot-builds/releases/download/4.8-stable/"
GODOT_ZIP = "Godot_v4.8-stable_linux.x86_64.zip"
TEMPLATES = "Godot_v4.8-stable_export_templates.tpz"  # a zip
LONGEST = 3 * 3600  # seconds for the part with the buttons
LIBRARY = "libbelt_sim.linux.template_release.x86_64.so"  # Zenith's
TO_END = 60  # seconds for the program to be gone after its last step
# What the launcher, Zenith and this script want of a bare Ubuntu 24.04; a desktop has nearly all of it.
PACKAGES = """xvfb libgl1 libegl1 libgl1-mesa-dri libvulkan1 mesa-vulkan-drivers libx11-6 libxcursor1 libxext6 libxi6 libxinerama1
    libxrandr2 libxrender1 libxkbcommon0 libfontconfig1 fonts-dejavu-core libdbus-1-3 dbus libasound2t64 libpulse0 libudev1 libstdc++6
    libglib2.0-bin xdg-utils desktop-file-utils unzip xz-utils curl ca-certificates python3-pil""".split()
# In the kit: what the launcher's checks read of the repository, and nothing more.
KIT = ["launcher", "client/scripts", "client/data", "client/shaders", "client/project.godot", "client/assets/branding",
       "client/assets/models/packs/fue5", "client/assets/models/packs/wube3dp", "docs/release-notes", *(f"docs/{d}.md" for d in ("USER-GUIDE", "ADDONS", "MODELLERS", "MODEL-PACK-STANDARD",
       "MODEL-PACK-ENTITIES", "PACK-ANIMATIONS", "TROUBLESHOOTING", "RUNNING", "ROADMAP")), "tools/check.py", "tools/child_job.py", "tools/check_pace.py", "tools/test_telemetry.py", "tools/safe_delete.py",
       "tools/models/pack_entities.json", "tools/release/leak_scan.py", "tools/release/GODOT-COPYRIGHT.txt", "server/download-headless.sh", "LICENSE", "CREDITS.md", "LICENSING.md", "README.md", "MODDING.md",
       "CONTRIBUTING.md"]
# Lines in the launcher's own log that say nothing about it, only about a computer without sound, desktop or graphics card.
HARMLESS = re.compile(r"ALSA|PulseAudio|audio driver|D-?Bus|dbus|speechd|portal|screensaver|XOpenIM|MESA|llvmpipe", re.I)


class Report:
    def __init__(self, out: pathlib.Path) -> None:
        self.out = out
        self.rows: list[tuple[str, str, bool | None, str]] = []
        self.facts: dict[str, str] = {}
        self.began = time.monotonic()

    def say(self, step: str, what: str, ok: bool | None, detail: str = "") -> bool:
        self.rows.append((step, what, ok, " ".join(str(detail).split())))
        print(f"{self.word(ok):8}{step}: {what}" + (f"  [{self.rows[-1][3][:300]}]" if detail else ""), flush=True)
        return bool(ok)

    @staticmethod
    def word(ok: bool | None) -> str:
        return "NOT RUN" if ok is None else "passed" if ok else "FAILED"

    def write(self) -> int:
        count = {w: sum(self.word(r[2]) == w for r in self.rows) for w in ("passed", "FAILED", "NOT RUN")}
        head = f"{count['passed']} passed, {count['FAILED']} failed, {count['NOT RUN']} not run, in {(time.monotonic() - self.began) / 60:.0f} minutes"
        lines = [f"# The launcher on Linux: {head}", "", *(f"- {k}: {v}" for k, v in self.facts.items()), "", "| Step | What | Result | |", "| --- | --- | --- | --- |"]
        lines += [f"| {s} | {w} | {self.word(ok)} | {d[:400].replace('|', '/')} |" for s, w, ok, d in self.rows]
        (self.out / "report.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
        print(f"\n{head}\nreport, pictures and logs: {self.out}")
        return 1 if count["FAILED"] else 0


def guarded(report: Report, step: str, work, *args):
    """What `work` gives; when it goes wrong, None and a line in the report, and the trial goes on with the next step."""
    try:
        return work(report, *args)
    except Exception as e:  # noqa: BLE001: whatever it is, the other steps are worth trying
        report.say(step, "it came to its end", False, f"{type(e).__name__}: {e}")
        return None


# --- windows, without another program (libX11 is there for the launcher itself) ------------------------------------------

class Attributes(ctypes.Structure):
    _fields_ = [(n, ctypes.c_int) for n in ("x", "y", "width", "height", "border", "depth")] + [("visual", ctypes.c_void_p), ("root", ctypes.c_ulong)] \
        + [(n, ctypes.c_int) for n in ("kind", "bit_gravity", "win_gravity", "backing_store")] + [("planes", ctypes.c_ulong), ("pixel", ctypes.c_ulong),
        ("save_under", ctypes.c_int), ("colormap", ctypes.c_ulong), ("installed", ctypes.c_int), ("map_state", ctypes.c_int), ("rest", ctypes.c_long * 8)]


class Picture(ctypes.Structure):
    _fields_ = [("width", ctypes.c_int), ("height", ctypes.c_int), ("xoffset", ctypes.c_int), ("format", ctypes.c_int), ("data", ctypes.c_void_p)] \
        + [(n, ctypes.c_int) for n in ("byte_order", "bitmap_unit", "bitmap_bit_order", "bitmap_pad", "depth", "bytes_per_line", "bits_per_pixel")]


class Message(ctypes.Structure):
    _fields_ = [("type", ctypes.c_int), ("serial", ctypes.c_ulong), ("send_event", ctypes.c_int), ("display", ctypes.c_void_p), ("window", ctypes.c_ulong),
                ("message_type", ctypes.c_ulong), ("format", ctypes.c_int), ("data", ctypes.c_long * 5), ("room", ctypes.c_long * 24)]


class X:
    def __init__(self) -> None:
        self.x = ctypes.CDLL("libX11.so.6")
        p, w, i = ctypes.c_void_p, ctypes.c_ulong, ctypes.c_int
        for name, gives, takes in [("XOpenDisplay", p, [ctypes.c_char_p]), ("XDefaultRootWindow", w, [p]), ("XInternAtom", w, [p, ctypes.c_char_p, i]),
                                   ("XQueryTree", i, [p, w, p, p, p, p]), ("XFree", i, [p]), ("XGetWindowAttributes", i, [p, w, p]),
                                   ("XGetWindowProperty", i, [p, w, w, ctypes.c_long, ctypes.c_long, i, w, p, p, p, p, p]), ("XSync", i, [p, i]),
                                   ("XGetImage", ctypes.POINTER(Picture), [p, w, i, i, ctypes.c_uint, ctypes.c_uint, w, i]), ("XSendEvent", i, [p, w, i, ctypes.c_long, p])]:
            f = getattr(self.x, name)
            f.restype, f.argtypes = gives, takes
        self.quiet = ctypes.CFUNCTYPE(i, p, p)(lambda _d, _e: 0)  # a window that closes meanwhile would end this program
        self.x.XSetErrorHandler(self.quiet)
        self.d = self.x.XOpenDisplay(None)
        if not self.d:
            raise RuntimeError("there is no X display")

    def _pid(self, window: int) -> int:
        kind, form, count, after, data = ctypes.c_ulong(), ctypes.c_int(), ctypes.c_ulong(), ctypes.c_ulong(), ctypes.c_void_p()
        self.x.XGetWindowProperty(self.d, window, self.x.XInternAtom(self.d, b"_NET_WM_PID", 0), 0, 1, 0, 0, *map(ctypes.byref, (kind, form, count, after, data)))
        if not data.value:
            return 0
        pid = ctypes.cast(data, ctypes.POINTER(ctypes.c_ulong))[0] if count.value and form.value == 32 else 0
        self.x.XFree(data)
        return int(pid)

    def window_of(self, pid: int) -> tuple[int, int, int]:
        """(its largest visible window, width, height), or zeros."""
        found = [(0, 0, 0, 0)]
        todo = [self.x.XDefaultRootWindow(self.d)]
        while todo:
            at = todo.pop()
            root, parent, children, count = ctypes.c_ulong(), ctypes.c_ulong(), ctypes.c_void_p(), ctypes.c_uint()
            if self.x.XQueryTree(self.d, at, *map(ctypes.byref, (root, parent, children, count))) and children.value:
                todo += list(ctypes.cast(children, ctypes.POINTER(ctypes.c_ulong * count.value)).contents)
                self.x.XFree(children)
            a = Attributes()
            if self._pid(at) == pid and self.x.XGetWindowAttributes(self.d, at, ctypes.byref(a)) and a.map_state == 2:
                found.append((a.width * a.height, at, a.width, a.height))
        return max(found)[1:]

    def close(self, window: int) -> None:
        """As its X does."""
        m = Message(33, 0, 1, self.d, window, self.x.XInternAtom(self.d, b"WM_PROTOCOLS", 0), 32)  # ClientMessage
        m.data[0] = self.x.XInternAtom(self.d, b"WM_DELETE_WINDOW", 0)
        self.x.XSendEvent(self.d, window, 0, 0, ctypes.byref(m))
        self.x.XSync(self.d, 0)

    def picture(self, window: int, width: int, height: int, file: pathlib.Path) -> bool:
        """Whether something is on it."""
        got = self.x.XGetImage(self.d, window, 0, 0, width, height, 0xFFFFFFFF, 2)  # ZPixmap
        if not got or got.contents.bits_per_pixel != 32:
            return False
        i = got.contents
        rows = ctypes.string_at(i.data, i.bytes_per_line * height)
        return save_png(file, b"".join(rows[y * i.bytes_per_line:][:width * 4] for y in range(height)), width, height) > 20


def save_png(file: pathlib.Path, bgrx: bytes, width: int, height: int) -> int:
    """Writes a picture; how many colours a sample of it has."""
    rgb = bytearray(width * height * 3)
    rgb[0::3], rgb[1::3], rgb[2::3] = bgrx[2::4], bgrx[1::4], bgrx[0::4]
    part = lambda name, data: struct.pack(">I", len(data)) + name + data + struct.pack(">I", zlib.crc32(name + data))  # noqa: E731
    lines = b"".join(b"\0" + rgb[y * width * 3:(y + 1) * width * 3] for y in range(height))
    file.write_bytes(b"\x89PNG\r\n\x1a\n" + part(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)) + part(b"IDAT", zlib.compress(lines, 6)) + part(b"IEND", b""))
    step = max(1, width * height // 4000)
    return len({bytes(rgb[p * 3:p * 3 + 3]) for p in range(0, width * height, step)})


def stays_loaded(library: pathlib.Path, mark: bool = False) -> bool:
    """Whether a Linux library has the mark that it is never unloaded, as `-z nodelete` sets it: one bit of its DT_FLAGS_1.
    `mark`: it has it now."""
    data = bytearray(library.read_bytes())
    table, (size, count) = struct.unpack_from("<Q", data, 40)[0], struct.unpack_from("<HH", data, 58)
    for i in range(count):
        kind, _flags, _addr, at, length = struct.unpack_from("<IQQQQ", data, table + i * size + 4)
        for entry in range(at, at + length if kind == 6 else at, 16):  # the section "dynamic"
            tag, value = struct.unpack_from("<QQ", data, entry)
            if tag == 0x6FFFFFFB and mark and not value & 0x8:
                struct.pack_into("<Q", data, entry + 8, value | 0x8)
                library.write_bytes(data)
                return True
            if tag == 0x6FFFFFFB:
                return bool(value & 0x8)
    return False


def helper(what: str, pid: int, rest: list[str]) -> int:
    """For app/tests/linux_trial.gd."""
    if what in ("mark", "marked"):
        return 0 if stays_loaded(pathlib.Path(rest[0]), what == "mark") else 1
    x = X()
    window, width, height = x.window_of(pid)
    if not window:
        print(f"process {pid} has no window")
        return 1
    if what == "window":
        return 0
    if what == "close":
        x.close(window)
        return 0
    good = x.picture(window, width, height, pathlib.Path(rest[0]))
    print(f"{width}x{height}" + ("" if good else ", and nothing on it"))
    return 0 if good else 1


# --- what has to be there --------------------------------------------------------------------------------------------

def setup(report: Report, tools: pathlib.Path, templates: bool) -> None:
    if shutil.which("apt-get"):
        apt = [*([] if os.geteuid() == 0 else ["sudo"]), "env", "DEBIAN_FRONTEND=noninteractive", "apt-get"]
        subprocess.run([*apt, "update", "-q"], stdout=subprocess.DEVNULL)
        done = subprocess.run([*apt, "install", "-y", "-q", "--no-install-recommends", *PACKAGES], capture_output=True, text=True)
        report.say("setup", "the packages are installed", done.returncode == 0, "" if done.returncode == 0 else done.stderr[-300:])
    else:
        report.say("setup", "the packages are installed", None, "no apt here; needed: " + " ".join(PACKAGES))
    tools.mkdir(parents=True, exist_ok=True)
    sums = urllib.request.urlopen(GODOT + "SHA512-SUMS.txt", timeout=60).read().decode()
    if not godot_in(tools):
        unpack(fetch(GODOT_ZIP, tools, sums), tools)
        report.say("setup", "Godot 4.8 for the checks", bool(godot_in(tools)))
    if templates and not (tools / "templates").is_dir():
        with zipfile.ZipFile(fetch(TEMPLATES, tools, sums)) as z:
            for name in ("templates/version.txt", "templates/linux_release.x86_64"):
                z.extract(name, tools)
        report.say("setup", "Godot's export templates for the package", True)


def fetch(name: str, to: pathlib.Path, sums: str) -> pathlib.Path:
    """A file of Godot's release, checked by its published SHA-512."""
    with urllib.request.urlopen(GODOT + name, timeout=60) as r, (to / name).open("wb") as f:
        shutil.copyfileobj(r, f, 1 << 20)
    with (to / name).open("rb") as f:
        if f"{hashlib.file_digest(f, 'sha512').hexdigest()}  {name}" not in sums:
            raise ValueError(f"{name} isn't the published one")
    return to / name


def build_package(report: Report, godot: str, tools: pathlib.Path, env: dict[str, str], out: pathlib.Path) -> None:
    """launcher/out/ gets the Linux package, as package_launcher.py makes it on any PC."""
    if (tools / "templates").is_dir():
        version = (tools / "templates/version.txt").read_text(encoding="utf-8").strip()
        shutil.copytree(tools / "templates", pathlib.Path(env["XDG_DATA_HOME"], "godot/export_templates", version), dirs_exist_ok=True)
    done = subprocess.run([sys.executable, str(LAUNCHER / "tools/package_launcher.py"), "--platform", "linux", "--godot", godot], env=env, capture_output=True,
                          text=True, encoding="utf-8", errors="replace", timeout=1800)
    (out / "package.log").write_text(done.stdout + done.stderr, encoding="utf-8")
    report.say("package", "it is built here", done.returncode == 0, (done.stdout + done.stderr)[-300:] if done.returncode else "")


def godot_in(tools: pathlib.Path) -> str:
    return next((str(p) for p in tools.glob("Godot_v4.8*_linux.x86_64") if p.is_file()), "")


def trial_zips(folder: pathlib.Path) -> list[pathlib.Path]:
    """The older one first."""
    return sorted(folder.glob(f"Zenith-Launcher-*-{'linux' if LINUX else 'windows'}-trial.zip"), key=lambda f: [int(n) for n in re.findall(r"\d+", f.name)])


def build_trials(report: Report, godot: str, env: dict[str, str], out: pathlib.Path, folder: pathlib.Path) -> None:
    for more in ([], ["--higher"]):
        done = subprocess.run([sys.executable, str(LAUNCHER / "tools/package_launcher.py"), "--platform", "linux" if LINUX else "windows", "--godot", godot, "--trial", str(folder), *more],
                              env=env, capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=1800)
        (out / f"trial-build{'-higher' if more else ''}.log").write_text(done.stdout + done.stderr, encoding="utf-8")
        report.say("package", "a trial build is made here", done.returncode == 0, (done.stdout + done.stderr)[-300:] if done.returncode else "")


def update(report: Report, zips: list[pathlib.Path], public: pathlib.Path, env: dict[str, str], out: pathlib.Path, work: pathlib.Path) -> None:
    """The launcher replaces itself with a newer one, and what can go wrong with that: update_trial.py, without a window."""
    if len(zips) < 2:
        return report.say("update", "the launcher updates itself", None, f"no newer trial build in {TRIALS}, and nothing to build it with")
    done = subprocess.run([sys.executable, str(LAUNCHER / "tools/update_trial.py"), "--out", str(work / "update"), "--old", str(zips[0]), "--new", str(zips[-1]), "--public", str(public)],
                          env=env, capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=3600)
    (out / "update.log").write_text(done.stdout + done.stderr, encoding="utf-8")
    wrong = [line for line in done.stdout.splitlines() if line.startswith("FAIL")] or [done.stderr[-300:]]
    report.say("update", "the launcher updates itself, and is whole again whatever goes wrong", done.returncode == 0, " / ".join(wrong)[:600] if done.returncode else "")
    for case, why in re.findall(r"^NOT RUN  (.+?): (.+)$", done.stdout, re.M):
        report.say("update", case, None, why)


def unpack(zip_file: pathlib.Path, to: pathlib.Path) -> None:
    """With the rights to run, which Python's own way leaves out."""
    with zipfile.ZipFile(zip_file) as z:
        for i in z.infolist():
            at = pathlib.Path(z.extract(i, to))
            if i.external_attr >> 16 & 0o111 and at.is_file():
                at.chmod(at.stat().st_mode | 0o111)


def system_lines() -> dict[str, str]:
    said = {}
    release = pathlib.Path("/etc/os-release")
    if release.is_file():
        said["system"] = (re.search(r'^PRETTY_NAME="?([^"\n]*)', release.read_text(encoding="utf-8"), re.M) or ["", "?"])[1]
    said["computer"] = f"{os.cpu_count()} processors, {shutil.disk_usage(ROOT).free / 1e9:.0f} GB free on the disk"
    said["kernel"] = platform.release()
    said["glibc"] = platform.libc_ver()[1]
    said["session"] = f"{os.environ.get('XDG_CURRENT_DESKTOP', 'no desktop')}, {os.environ.get('XDG_SESSION_TYPE', 'no session')}"
    said["programs"] = ", ".join(f"{t}{'' if shutil.which(t) else ' MISSING'}" for t in ("unzip", "bsdtar", "xdg-open", "gio", "ps", "Xvfb"))
    return said


def get_factorio(report: Report, work: pathlib.Path, downloads: pathlib.Path | None, home: pathlib.Path) -> pathlib.Path | None:
    """Factorio's free headless build in another library of a Steam that isn't there."""
    place = work / "Steam Bücherei 2" / "steamapps" / "common" / "Factorio"
    kept = sorted(downloads.glob("factorio*.tar.xz")) if downloads else []
    why = ""
    for channel in ["kept"] if kept else ["stable", "latest"]:
        server = work / "server"
        server.mkdir(exist_ok=True)
        if kept:
            with tarfile.open(kept[-1]) as t:
                t.extractall(server, filter="tar")
        else:
            shutil.copy2(ROOT / "server" / "download-headless.sh", server)
            got = subprocess.run(["bash", str(server / "download-headless.sh"), channel], capture_output=True, text=True, timeout=1800)
            why = got.stderr[-200:]
        info = server / "factorio/data/base/info.json"
        version = json.loads(info.read_text(encoding="utf-8"))["version"] if info.is_file() else ""
        if [int(n) for n in version.split(".")[:2] if n] >= [2, 1]:
            place.parent.mkdir(parents=True)
            (server / "factorio").rename(place)
            steam = home / ".local/share/Steam/steamapps"
            steam.mkdir(parents=True)
            (steam / "libraryfolders.vdf").write_text('"libraryfolders"\n{\n' + "".join(
                f'\t"{n}"\n\t{{\n\t\t"path"\t\t"{p}"\n\t}}\n' for n, p in enumerate((steam.parent, place.parents[2]))) + "}\n", encoding="utf-8")
            report.say("Factorio", "its headless build is there, as in a Steam library", True, version)
            return place / "bin/x64/factorio"
        why = f"Factorio {version} is too old for Zenith" if version else why
    report.say("Factorio", "its headless build is there, as in a Steam library", False, why)
    return None


def fetch_zenith(report: Report, out: pathlib.Path, versions: list[str], kept: pathlib.Path) -> pathlib.Path:
    """The Linux downloads of these versions in a folder, checked by GitHub's SHA-256, and GitHub's list beside them."""
    here = out / "downloads"
    here.mkdir(exist_ok=True)
    said = kept.read_bytes() if kept.is_file() else urllib.request.urlopen(RELEASES, timeout=60).read()
    (here / "releases.json").write_bytes(said)
    for asset in zenith_assets(json.loads(said), versions):
        to = here / asset["name"]
        with urllib.request.urlopen(asset["browser_download_url"], timeout=60) as r, to.open("wb") as f:
            shutil.copyfileobj(r, f, 1 << 20)
        with to.open("rb") as f:
            report.say("downloads", f"{to.name} comes through the proxy", "sha256:" + hashlib.file_digest(f, "sha256").hexdigest() == asset["digest"])
    return here


def zenith_assets(releases: list[dict], versions: list[str]) -> list[dict]:
    return [a for v in versions for r in releases if r["tag_name"] == "v" + v for a in r["assets"] if a["name"] == f"Zenith-{v}-linux.zip"]


def serve(files: dict[str, pathlib.Path]) -> http.server.ThreadingHTTPServer:
    """They are at a port of 127.0.0.1 from now on."""

    class One(http.server.BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"

        def do_GET(self) -> None:
            file = files.get(self.path)
            if file is None:
                self.send_error(404)
                return
            size = file.stat().st_size
            m = re.fullmatch(r"bytes=(\d+)-(\d*)", self.headers.get("Range", ""))
            first, last = (int(m[1]), min(int(m[2] or size), size - 1)) if m else (0, size - 1)
            self.send_response(206 if m else 200)
            self.send_header("Content-Length", str(last - first + 1))
            if m:
                self.send_header("Content-Range", f"bytes {first}-{last}/{size}")
            self.end_headers()
            try:
                with file.open("rb") as f:
                    f.seek(first)
                    left = last - first + 1
                    while left > 0 and (block := f.read(min(1 << 20, left))):
                        self.wfile.write(block)
                        left -= len(block)
            except OSError:
                pass  # cancelled

        def log_message(self, *_args: object) -> None:
            pass

    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), One)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server


# --- the run ---------------------------------------------------------------------------------------------------------

def folders(work: pathlib.Path) -> dict[str, str]:
    """The user's folders for every program of the trial."""
    home = work / "home ü"
    if not LINUX:
        return {"APPDATA": str(home / "roaming"), "LOCALAPPDATA": str(home / "local")}
    return {"HOME": str(home), "XDG_DATA_HOME": str(home / ".local/share"), "XDG_CONFIG_HOME": str(home / ".config"), "XDG_CACHE_HOME": str(home / ".cache")}


def screen(report: Report, real: bool, env: dict[str, str], out: pathlib.Path) -> subprocess.Popen | None:
    """A screen of our own, or the one somebody looks at. DISPLAY in `env` says which."""
    if real:
        env.setdefault("XAUTHORITY", str(pathlib.Path.home() / ".Xauthority"))
        report.say("screen", "the desktop's own", bool(env.get("DISPLAY")), env.get("DISPLAY", "DISPLAY isn't set"))
        return None
    if not shutil.which("Xvfb"):
        env.pop("DISPLAY", None)
        report.say("screen", "one of its own (Xvfb)", False, "Xvfb isn't installed; --setup does it")
        return None
    for name in ("WAYLAND_DISPLAY", "XAUTHORITY"):
        env.pop(name, None)
    env |= {"XDG_SESSION_TYPE": "x11", "LIBGL_ALWAYS_SOFTWARE": "1"}
    read, write = os.pipe()
    with (out / "xvfb.log").open("wb") as log:
        x = subprocess.Popen(["Xvfb", "-displayfd", str(write), "-screen", "0", "1920x1200x24", "-nolisten", "tcp"], pass_fds=[write], stdout=log, stderr=log)
    os.close(write)
    with os.fdopen(read) as said:
        number = said.readline().strip()  # the whole line: it writes the number and the line's end apart, and dies when nobody takes the second
    env["DISPLAY"] = ":" + number
    report.say("screen", "one of its own (Xvfb)", number != "", env["DISPLAY"])
    return x


def as_a_player(report: Report, program: pathlib.Path, env: dict[str, str], out: pathlib.Path) -> None:
    """The program as it is, started without any option, twice, and closed by its window's X."""
    step = "start"
    started = time.monotonic()
    with (out / "start.log").open("wb") as log:
        first = subprocess.Popen([str(program)], env=env, cwd="/", stdout=log, stderr=log, stdin=subprocess.DEVNULL)
    x, found = None, (0, 0, 0)
    while found[0] == 0 and first.poll() is None and time.monotonic() - started < 60:
        time.sleep(0.2)
        x = x or X()
        found = x.window_of(first.pid)
    if not report.say(step, "the program opens its window", found[0] != 0, f"{found[1]}x{found[2]} after {time.monotonic() - started:.1f} s" if found[0]
                      else f"exit code {first.poll()}; " + (out / "start.log").read_text(encoding="utf-8", errors="replace")[-300:]):
        first.kill()
        return
    time.sleep(5)
    report.say(step, "something is drawn in it", x.picture(*x.window_of(first.pid), out / "as-a-player.png"))
    again = subprocess.run([str(program)], env=env, cwd="/", capture_output=True, text=True, timeout=60)
    report.say(step, "started again, it hands over to the one that is open", again.returncode == 0 and "open already" in again.stdout and first.poll() is None, again.stdout[-120:])
    x.close(x.window_of(first.pid)[0])
    try:
        code = first.wait(20)
    except subprocess.TimeoutExpired:
        first.kill()
        code = "none, it had to be stopped"
    report.say(step, "its window's X closes it", code == 0, f"exit code {code}")
    own = pathlib.Path(env["XDG_DATA_HOME"]) / "godot/app_userdata/Zenith Launcher"
    report.say(step, "it keeps its files in the data folder and nowhere else", (own / "launcher.cfg").is_file() and not (program.parent / "launcher.cfg").exists(), str(own))


def drive(report: Report, folder: pathlib.Path, env: dict[str, str], out: pathlib.Path, options: list[str], drawn: bool) -> None:
    """A trial build of the same source with a script beside it that presses its buttons: the public one takes none."""
    (folder / "override.cfg").write_text(f'[autoload]\n\nLinuxTrial="*{DRIVER.as_posix()}"\n', encoding="utf-8", newline="\n")
    steps, log_file = out / "steps.jsonl", out / "launcher.log"
    steps.unlink(missing_ok=True)
    zips = out / "work" / "zips"
    zips.mkdir(parents=True, exist_ok=True)
    line = [str(folder / PROGRAM), *([] if drawn else ["--headless"]), "--audio-driver", "Dummy", "--log-file", str(log_file), "--", f"--trial-out={out.as_posix()}",
            f"--trial-python={sys.executable}", f"--trial-tool={pathlib.Path(__file__).as_posix()}", *options]
    with (out / "launcher.out").open("wb") as said:
        run = subprocess.Popen(line, env=env, stdout=said, stderr=said, stdin=subprocess.DEVNULL, creationflags=0 if LINUX else 0x08004000)
    seen, through = 0, False
    until = time.monotonic() + LONGEST
    while True:
        ended = run.poll() is not None
        rows = steps.read_text(encoding="utf-8").split("\n")[:-1] if steps.is_file() else []  # whole lines only
        for row in rows[seen:]:
            r = json.loads(row)
            report.say(r["step"], r["what"], r["ok"], r["detail"])
        seen = len(rows)
        if not through and rows and json.loads(rows[-1])["step"] == "the end":
            through, until = True, time.monotonic() + TO_END
        keep_zips(env, zips)
        if ended:
            break
        if time.monotonic() > until:
            run.kill()
        time.sleep(0.5)
    if through:
        report.say("the end", "the launcher's program ends when it is closed", run.returncode == 0, f"exit code {run.returncode}, {os.cpu_count()} processors")
    else:
        report.say("buttons", "the launcher came to the end of the trial", False, f"exit code {run.returncode}; see launcher.log")
    wrong = [x for x in (log_file.read_text(encoding="utf-8", errors="replace") if log_file.is_file() else "").splitlines()
             if re.match(r"\s*(?:\w+ )?(?:ERROR|Parse Error): ", x) and not HARMLESS.search(x)]
    report.say("buttons", "no error in its log", not wrong, " / ".join(dict.fromkeys(wrong))[:600])


def cache_of(env: dict[str, str]) -> pathlib.Path:
    return pathlib.Path(env["XDG_DATA_HOME"], "godot/app_userdata/Zenith Launcher/cache") if LINUX else pathlib.Path(env["APPDATA"], "Godot/app_userdata/Zenith Launcher/cache")


def keep_zips(env: dict[str, str], to: pathlib.Path) -> None:
    """The launcher deletes a download it has unpacked: a second name for it keeps it for installed_right()."""
    for f in (cache_of(env) / "downloads").glob("Zenith-[0-9]*.zip"):
        try:
            os.link(f, to / f.name)
        except OSError:
            pass  # there already, or gone


def installed_right(zip_file: pathlib.Path, folder: pathlib.Path) -> tuple[list[str], list[str]]:
    """(the files that aren't as in the zip, those without the right to run that they have there)."""
    wrong, lame = [], []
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
            elif LINUX and i.create_system == 3 and i.external_attr >> 16 & 0o111 and not os.access(f, os.X_OK):
                lame.append(i.filename)
    return wrong, lame


def in_trash(place: pathlib.Path, name: str) -> bool:
    return any(f.name.startswith(name) for f in (place / "Trash/files").glob("*"))


def left_running(work: pathlib.Path) -> list[tuple[int, str]]:
    """Programs of the trial that still run."""
    out = []
    for p in pathlib.Path("/proc").glob("[0-9]*"):
        try:
            exe = os.readlink(p / "exe")
        except OSError:
            continue
        if exe.startswith(str(work)):
            out.append((int(p.name), exe))
    return out


def private(zip_file: pathlib.Path, words: list[str]) -> list[str]:
    """Which of these are in the bug report."""
    with zipfile.ZipFile(zip_file) as z:
        text = "\n".join(z.read(n).decode("utf-8", "replace") for n in z.namelist())
    return [w for w in words if len(w) > 2 and re.search(rf"(?i)(?<![a-z0-9]){re.escape(w)}(?![a-z0-9])", text)]


def after(report: Report, work: pathlib.Path, out: pathlib.Path, env: dict[str, str], old: str, downloads: pathlib.Path | None) -> None:
    """What the launcher left on the disk."""
    data = pathlib.Path(env["XDG_DATA_HOME"] if LINUX else env["LOCALAPPDATA"])
    system = "linux" if LINUX else "windows"
    zips = {re.search(r"\d+\.\d+\.\d+", f.name)[0]: f for place in (work / "zips", downloads) if place for f in place.glob(f"Zenith-[0-9]*-{system}.zip")}
    versions = [v for v in (data / "Zenith/versions").glob("*") if v.is_dir()]
    if not any(v.name in zips for v in versions):
        report.say("on the disk", "every file is as in the download, and programs may be run", None, "no version was installed, or its download wasn't kept")
    for v in versions:
        if v.name in zips:
            wrong, lame = installed_right(zips[v.name], v)
            wrong = [w for w in wrong if not w.endswith("/" + LIBRARY)]  # the trial itself has marked it
            report.say("on the disk", f"every file of {v.name} is as in the download", not wrong, ", ".join(wrong[:8]))
            report.say("on the disk", f"the programs and scripts of {v.name} may be run", not lame if LINUX else None, ", ".join(lame))
    if LINUX and versions:
        report.say("on the disk", f"{old} is in the trash", in_trash(data, old), str(data / "Trash/files"))
        report.say("on the disk", "nothing unfinished is left", not list((data / "Zenith/versions").glob(".*")))
    entry = out / "zenith-launcher.desktop"
    if entry.is_file() and shutil.which("desktop-file-validate"):
        said = subprocess.run(["desktop-file-validate", str(entry)], capture_output=True, text=True)
        report.say("applications menu", "the entry is as the desktops' own check wants it", said.returncode == 0, said.stdout + said.stderr)
    else:
        report.say("applications menu", "the entry is as the desktops' own check wants it", None, "no entry was made, or desktop-file-validate isn't installed")
    zip_file = out / "bug-report.zip"
    if zip_file.is_file():
        user = os.environ.get("USER", "")
        found = private(zip_file, [platform.node().split(".")[0], env.get("HOME", ""), *([user] if user not in ("", "root", "ubuntu", "deck", "user", "runner") else [])])
        report.say("bug report", "neither the user's name nor the computer's nor the home folder is in it", not found, f"{len(found)} of them are")
    if LINUX:
        left = left_running(work)
        report.say("the end", "nothing of it still runs", not left, ", ".join(e for _p, e in left))
        for pid, _exe in left:
            if pid > 0:
                os.kill(pid, signal.SIGKILL)


def checks(report: Report, godot: str, env: dict[str, str], out: pathlib.Path) -> None:
    if not godot:
        report.say("checks", "the launcher's own checks", None, "Godot 4.8 isn't here: --setup gets it, or --godot names it")
        return
    line = [sys.executable, str(LAUNCHER / "tools" / "check.py"), *(["--shots", str(out / "shots")] if env.get("DISPLAY") else [])]
    done = subprocess.run(line, env={**env, "GODOT": godot, "ZENITH_CHECK_PATIENCE": "4"}, capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=3600)
    (out / "checks.log").write_text(done.stdout + done.stderr, encoding="utf-8")
    for state, name in re.findall(r"^(ok  |FAIL|skip)  (\S.*?)(?:  .*)?$", done.stdout, re.M):
        report.say("checks", name, {"ok  ": True, "FAIL": False}.get(state), "see checks.log" if state == "FAIL" else "")
    if done.returncode != 0 and "FAIL" not in done.stdout:
        report.say("checks", "the launcher's own checks", False, (done.stdout + done.stderr)[-300:])


# --- the kit ---------------------------------------------------------------------------------------------------------

def make_kit(file: pathlib.Path, package: pathlib.Path, trials: pathlib.Path) -> int:
    """One zip with everything but the downloads, as the last commit has it."""
    raw = subprocess.run(["git", "-c", "core.autocrlf=false", "archive", "--format=zip", "--prefix=zenith/", "HEAD", *KIT], cwd=ROOT, capture_output=True, check=True).stdout
    file.write_bytes(raw)
    with zipfile.ZipFile(file, "a", zipfile.ZIP_DEFLATED) as z:
        for f in trials.glob("Zenith-Launcher-*-linux-trial.zip"):
            z.write(f, f"zenith/{TRIALS}/{f.name}", zipfile.ZIP_STORED)
        z.write(package, f"zenith/launcher/out/{package.name}", zipfile.ZIP_STORED)
        z.writestr("zenith/launcher/out/releases.json", urllib.request.urlopen(RELEASES, timeout=60).read())
    scan = subprocess.run([sys.executable, str(ROOT / "tools/release/leak_scan.py"), str(file), "--local-paths"], capture_output=True, text=True)
    print((scan.stdout + scan.stderr).strip())
    if scan.returncode:
        file.unlink()
        print("the scan found something private, so the kit was deleted")
        return 1
    print(f"{file} ({file.stat().st_size / 1e6:.0f} MB). On the Linux computer, in an empty folder:\n"
          f"  python3 -m zipfile -e {file.name} . && python3 zenith/launcher/tools/linux_trial.py --setup")
    return 0


def main() -> int:
    if len(sys.argv) > 3 and sys.argv[1] == "--helper":
        return helper(sys.argv[2], int(sys.argv[3]), sys.argv[4:])
    version = re.search(r'^config/version="([\d.]+)"', (LAUNCHER / "app/project.godot").read_text(encoding="utf-8"), re.M)[1]
    ap = argparse.ArgumentParser(description="The packed launcher on a real Linux.")
    ap.add_argument("--setup", action="store_true", help="install the packages it needs with apt, and get Godot 4.8")
    ap.add_argument("--screen", action="store_true", help="use the desktop's own screen, not one of its own (Xvfb)")
    ap.add_argument("--out", type=pathlib.Path, default=pathlib.Path("zenith-linux-trial"), help="report, pictures, logs and the work folder")
    ap.add_argument("--package", type=pathlib.Path, help="the launcher's zip (default: the one in launcher/out)")
    ap.add_argument("--downloads", type=pathlib.Path, help="a folder with downloads to use in place of the internet")
    ap.add_argument("--releases", type=pathlib.Path, help="GitHub's answer about the releases, kept from before (when it limits requests)")
    ap.add_argument("--no-github", action="store_true", help="don't ask GitHub for the list, take --releases")
    ap.add_argument("--old", default="0.2.2")
    ap.add_argument("--new", default="0.3.3")
    ap.add_argument("--godot", default=os.environ.get("GODOT", ""))
    ap.add_argument("--no-checks", action="store_true", help="only the packed program")
    ap.add_argument("--no-game", action="store_true", help="without Factorio and without starting Zenith")
    ap.add_argument("--keep", action="store_true", help="leave the work folder (over 5 GB)")
    ap.add_argument("--kit", type=pathlib.Path, help="make the one file for a Linux computer, and stop")
    ap.add_argument("--trials", type=pathlib.Path, default=ROOT / TRIALS, help="the folder with the two trial zips (update_trial.py --out <dir> --build linux makes them in <dir>/zips)")
    args = ap.parse_args()
    args.package = args.package or LAUNCHER / "out" / f"Zenith-Launcher-{version}-{'linux' if LINUX or args.kit else 'windows'}.zip"
    build = not args.package.is_file()
    if build and (args.kit or not LINUX or not (args.setup or args.godot)):
        print(f"{args.package} isn't there: python launcher/tools/package_launcher.py --platform linux")
        return 1
    if args.kit:
        if len(list(args.trials.glob("Zenith-Launcher-*-linux-trial.zip"))) != 2:
            print(f"{args.trials} hasn't got the two trial zips: python launcher/tools/update_trial.py --out <dir> --build linux, then --trials <dir>/zips")
            return 1
        return make_kit(args.kit.resolve(), args.package, args.trials)

    out = args.out.resolve()
    work = out / "work"
    if work.exists():
        print(f"{work} is from another trial: delete it, or name another --out")
        return 1
    work.mkdir(parents=True)
    report = Report(out)
    tools = out / "tools"
    if args.setup and LINUX:
        guarded(report, "setup", setup, tools, build)
    report.facts = system_lines()
    print("\n".join(f"{k}: {v}" for k, v in report.facts.items()), flush=True)
    env = {**os.environ, "LANG": os.environ.get("LANG") or "C.UTF-8", **folders(work)}
    home = work / "home ü"
    for name in folders(work).values():
        pathlib.Path(name).mkdir(parents=True, exist_ok=True)
    options = [f"--trial-old={args.old}", f"--trial-new={args.new}"]
    x = screen(report, args.screen, env, out) if LINUX else None
    drawn = LINUX and "DISPLAY" in env and env["DISPLAY"] not in ("", ":")
    os.environ["DISPLAY"] = env.get("DISPLAY", "")  # for X() in this program
    if "XAUTHORITY" in env:
        os.environ["XAUTHORITY"] = env["XAUTHORITY"]
    # Godot asks for this atom once, at its start, and only takes one that is there: a window manager makes it, an empty
    # screen has none, and no window could be asked to close. Xvfb forgets it with its last connection, so this one stays.
    keeps = guarded(report, "screen", lambda _report: X()) if x is not None and drawn else None
    if keeps:
        keeps.x.XInternAtom(keeps.d, b"WM_DELETE_WINDOW", 0)
        keeps.x.XSync(keeps.d, 0)
    try:
        if not args.no_checks:
            guarded(report, "checks", checks, args.godot or godot_in(tools), env, out)
        if build:
            guarded(report, "package", build_package, args.godot or godot_in(tools), tools, env, out)
        godot = args.godot or godot_in(tools)
        if not trial_zips(args.trials) and godot:
            args.trials = work / "trials"
            guarded(report, "package", build_trials, godot, env, out, args.trials)
        trials = trial_zips(args.trials)
        guarded(report, "update", update, trials, args.package.resolve(), env, out, work)
        folder = work / "Zenith Launcher ü"
        unpack(args.package, folder)
        folder = next(folder.iterdir())
        program = folder / PROGRAM
        report.say("package", "the program may be run once it is unpacked", program.is_file() and os.access(program, os.X_OK), str(oct(program.stat().st_mode & 0o777)))
        if LINUX:
            # The stand-in for the browser and the file manager writes down what it is told to open.
            stand_in, opened = work / "bin" / "xdg-open", out / "opened.txt"
            stand_in.parent.mkdir()
            stand_in.write_text(f'#!/bin/sh\nprintf \'%s\\n\' "$1" >> "{opened}"\n', encoding="utf-8")
            stand_in.chmod(0o755)
            env["PATH"] = f"{stand_in.parent}:{env['PATH']}"
            options.append(f"--trial-opened={opened}")
        if drawn:
            guarded(report, "start", as_a_player, program, env, out)
        else:
            report.say("start", "the program opens its window, once, and closes", None, "no screen")
        factorio = guarded(report, "Factorio", get_factorio, work, args.downloads, home) if LINUX and not args.no_game else None
        if factorio:
            options.append(f"--trial-factorio={factorio}")
            options += ["--trial-game"] if drawn else []
        kept = args.releases or LAUNCHER / "out" / "releases.json"  # the kit has one
        if LINUX and not args.downloads and urllib.request.getproxies().get("https"):
            args.downloads, args.no_github = guarded(report, "downloads", fetch_zenith, out, [args.old, args.new], kept), True
            kept = args.downloads / "releases.json" if args.downloads else kept
        if kept.is_file():
            options.append(f"--trial-releases={kept.resolve().as_posix()}")
        if args.no_github:
            options.append("--trial-no-github")
        here = {f"/{f.name}": f for f in args.downloads.glob("Zenith-[0-9]*.zip")} if args.downloads else {}
        port = serve(here).server_address[1] if here else 0
        for which, v in (("old", args.old), ("new", args.new)):
            name = f"/Zenith-{v}-{'linux' if LINUX else 'windows'}.zip"
            if name in here:
                options.append(f"--trial-{which}-url=http://127.0.0.1:{port}{name}")
        if trials:
            unpack(trials[0], work / "Trial ü")
            drive(report, next((work / "Trial ü").iterdir()), env, out, options, drawn)
        else:
            report.say("buttons", "its buttons are pressed", None, "no trial build, and nothing to build it with")
        guarded(report, "on the disk", after, work, out, env, args.old, args.downloads)
        for kind, place in (("zenith", "godot/app_userdata/Zenith/logs"), ("server", "godot/app_userdata/Zenith/server-data")):
            for f in (home / ".local/share" / place).glob("*.log"):
                shutil.copy2(f, out / f"{kind}-{f.name}")
    except Exception as e:  # noqa: BLE001: what was found until then is still worth its report
        report.say("the trial", "it came to its end", False, f"{type(e).__name__}: {e}")
        raise
    finally:
        if x is not None:
            x.terminate()
        code = report.write()
        if not args.keep:
            safe_delete.remove_tree(work)
    return code


if __name__ == "__main__":
    sys.exit(main())
