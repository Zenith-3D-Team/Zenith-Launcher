#!/usr/bin/env python3
"""The community catalogue's tool: checks the entries, looks into a submitted zip, builds and signs the catalogue.

    python hub.py check                                     every entry in entries/ is as README.md says
    python hub.py inspect <zip> [--kind addon|pack] [--factorio <Factorio's folder>]
                                                            what a reviewer needs to know, and the version block to paste
    python hub.py keygen <folder>                           the signing key pair (never inside a repository)
    python hub.py build --out <folder> [--key <private.pem>] [--files <folder> --base-url <https://...>]
                                                            the files to host
    python hub.py ship                                      the unsigned copy that goes with the launcher
    python hub.py serve <folder> [--port 35590]             the built folder on this PC only, for trying it

Python's standard library only; the RSA is Godot's (sign.gd), found by --godot, $GODOT or `godot` on the PATH.
The same input always gives the same files.
"""

from __future__ import annotations

import argparse
import functools
import hashlib
import html
import http.server
import json
import os
import pathlib
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import urllib.parse
import zipfile

HUB = pathlib.Path(__file__).resolve().parent
ENTRIES = HUB / "entries"
SHIPPED = HUB.parent / "app" / "data" / "catalog.json"
SCHEMA = 1
KINDS = {"addon": "addons", "pack": "packs"}

ID = re.compile(r"[a-z0-9][a-z0-9_-]{1,63}\Z")
VERSION = re.compile(r"\d{1,6}(\.\d{1,6}){1,3}\Z")
SHA = re.compile(r"[0-9a-f]{64}\Z")
DATE = re.compile(r"\d{4}-\d{2}-\d{2}\Z")
NEWS = re.compile(r"\d{3}-[a-z0-9-]+\Z")
MIRROR = "mirror:"  # a version's or picture's url when only this catalogue's host has the file (build --files)
SUMMARY_MAX = 120
TEAM = "https://github.com/Zenith-3D-Team/"
## A pack is installed as <id>.zip in Zenith's models folder: names a download already has there would be replaced.
RESERVED_PACKS = {"zenith", "default", "cozy", "grimindustrial", "grim-industrial"}
NOT_ALLOWED = re.compile(r"all rights reserved|to be decided|unknown|proprietary|tbd", re.I)

## inspect: what a zip may hold. The launcher checks the names the same way (app/scripts/core/content.gd).
MAX_FILES = 20000
MAX_UNPACKED = {"addon": 512 << 20, "pack": 6 << 30}
MAX_RATIO = 200
RATIO_FROM = 10 << 20
PROGRAMS = {".dll", ".so", ".dylib", ".exe", ".com", ".scr", ".msi", ".bat", ".cmd", ".ps1", ".psm1", ".sh", ".vbs", ".js",
            ".jar", ".py", ".lnk", ".pck", ".gdc", ".gdextension", ".wasm", ".app", ".elf", ".x86_64", ".arm64", ".reg"}
MAGIC = [(b"MZ", "a Windows program or library"), (b"\x7fELF", "a Linux program or library"), (b"#!", "a script for a shell"),
         (b"\xcf\xfa\xed\xfe", "a macOS program or library"), (b"\xca\xfe\xba\xbe", "a macOS program or library"),
         (b"GDPC", "a Godot pack")]
WATCHED = [
    (r"\bOS\s*\.\s*(execute|execute_with_pipe|create_process|create_instance|kill)\b", "starts or stops programs"),
    (r"\bOS\s*\.\s*(shell_open|shell_show_in_file_manager)\b", "opens a file, folder or web page"),
    (r"\b(HTTPRequest|HTTPClient|StreamPeerTCP|StreamPeerTLS|PacketPeerUDP|TCPServer|UDPServer|WebSocketPeer|ENetConnection|ENetMultiplayerPeer|WebRTC\w*)\b",
     "uses the network"),
    (r"\bOS\s*\.\s*(get_environment|set_environment|get_unique_id|get_cmdline_\w+)\b", "reads things about the computer"),
    (r"\b(load_resource_pack|GDExtensionManager|load_extension)\b", "loads other code"),
    (r"\b(source_code|GDScript\s*\.\s*new|bytes_to_var_with_objects|allow_objects)\b", "makes code while it runs"),
    (r"\bDisplayServer\s*\.\s*clipboard_get\b", "reads the clipboard"),
]
FILES = re.compile(r"\b(FileAccess\s*\.\s*(open\w*|get_file_as_\w+)|DirAccess\s*\.\s*\w+|ResourceSaver\s*\.\s*save|ConfigFile)\b")
MIN_COPY = 1024  # client/scripts/world/pack_check.gd MIN_SIZE: smaller files are the same by chance


class HubError(Exception):
    """What went wrong, for the person at the keyboard."""


def version_key(text: str) -> tuple[int, ...]:
    parts = [int(p) for p in text.split(".")]
    while parts and parts[-1] == 0:
        parts.pop()
    return tuple(parts)


def dump(data: object) -> bytes:
    return (json.dumps(data, indent=2, ensure_ascii=False) + "\n").encode("utf-8")


def read_json(path: pathlib.Path) -> object:
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as err:
        raise HubError(f"{path.name}: can't be read as JSON ({err})") from err


# --- check ----------------------------------------------------------------------------------------------------------

def _url_problem(url: object, mirror: bool) -> str:
    if not isinstance(url, str):
        return "isn't text"
    if mirror and url.startswith(MIRROR):
        name = url[len(MIRROR):]
        return "" if name and safe_name(name) == "" and "/" not in name else "names no file after mirror:"
    try:
        parts = urllib.parse.urlsplit(url)
    except ValueError:
        return "isn't an address"
    if parts.scheme != "https" or not parts.hostname:
        return "must start with https://"
    if parts.username or parts.password or any(c.isspace() for c in url):
        return "has a name, password or space in it"
    return ""


def _check_version(v: object, where: str, out: list[str]) -> None:
    if not isinstance(v, dict):
        out.append(f"{where}: isn't an object")
        return
    for key in ("version", "url", "sha256", "released", "zenith_min", "changes"):
        if not isinstance(v.get(key), str) or not v[key].strip():
            out.append(f"{where}: {key} is missing")
    for key in ("version", "zenith_min", "zenith_max"):
        if isinstance(v.get(key), str) and v[key].strip() and not VERSION.match(v[key]):
            out.append(f"{where}: {key} \"{v[key]}\" isn't a version (1.2.3)")
    if "zenith_max" in v and not isinstance(v["zenith_max"], str):
        out.append(f"{where}: zenith_max must be text")
    if isinstance(v.get("url"), str):
        problem = _url_problem(v["url"], True)
        if problem:
            out.append(f"{where}: url {problem}")
        elif not urllib.parse.urlsplit(v["url"]).path.lower().endswith(".zip"):
            out.append(f"{where}: url doesn't end in .zip")
    if isinstance(v.get("sha256"), str) and not SHA.match(v["sha256"]):
        out.append(f"{where}: sha256 must be 64 lower case hex digits")
    if isinstance(v.get("released"), str) and not DATE.match(v["released"]):
        out.append(f"{where}: released must be YYYY-MM-DD")
    if not isinstance(v.get("size"), int) or isinstance(v.get("size"), bool) or v["size"] <= 0:
        out.append(f"{where}: size must be the zip's bytes")
    if "api" in v and (isinstance(v["api"], bool) or not isinstance(v["api"], (int, float)) or v["api"] <= 0):
        out.append(f"{where}: api must be a number")


def check_entry(e: object, kind: str, stem: str) -> list[str]:
    """What is wrong with one entry; empty when nothing is."""
    where = f"{KINDS[kind]}/{stem}.json"
    if not isinstance(e, dict):
        return [f"{where}: isn't an object"]
    out: list[str] = []
    for key in ("id", "kind", "name", "author", "summary", "description", "licence", "homepage", "source"):
        if not isinstance(e.get(key), str) or not e[key].strip():
            out.append(f"{where}: {key} is missing")
    entry_id = str(e.get("id", ""))
    if not ID.match(entry_id):
        out.append(f"{where}: id must be lower case letters, digits, - and _")
    if entry_id != stem:
        out.append(f"{where}: id \"{entry_id}\" isn't the file's name")
    if e.get("kind") != kind:
        out.append(f"{where}: kind must be \"{kind}\"")
    if kind == "pack" and entry_id in RESERVED_PACKS:
        out.append(f"{where}: Zenith's downloads already have a pack of this name")
    summary = str(e.get("summary", ""))
    if "\n" in summary or len(summary) > SUMMARY_MAX:
        out.append(f"{where}: summary must be one line of at most {SUMMARY_MAX} characters")
    if NOT_ALLOWED.search(str(e.get("licence", ""))):
        out.append(f"{where}: licence \"{e['licence']}\" doesn't allow passing the files on")
    for key in ("homepage", "source"):
        if isinstance(e.get(key), str) and e[key].strip():
            problem = _url_problem(e[key], False)
            if problem:
                out.append(f"{where}: {key} {problem}")
    if not isinstance(e.get("team"), bool):
        out.append(f"{where}: team must be true or false")
    elif e["team"]:  # shown under Official, and installed without the question others get
        links = [e.get("source"), *[v.get("url") for v in e.get("versions") or [] if isinstance(v, dict)]]
        if not all(str(link).startswith((TEAM, MIRROR)) for link in links) or not str(e.get("source")).startswith(TEAM):
            out.append(f"{where}: team is for Zenith-3D-Team's own: source and every version's url must be under {TEAM}")
    tags = e.get("tags")
    if not isinstance(tags, list) or not all(isinstance(t, str) and t.strip() == t and t == t.lower() and t for t in tags):
        out.append(f"{where}: tags must be a list of lower case words")
    pictures = e.get("pictures")
    if not isinstance(pictures, list):
        out.append(f"{where}: pictures must be a list")
        pictures = []
    for i, p in enumerate(pictures):
        at = f"{where}: picture {i + 1}"
        if not isinstance(p, dict):
            out.append(f"{at}: isn't an object")
            continue
        # Only this catalogue's own host: another one would see who looks at the entry.
        if not str(p.get("url", "")).startswith(MIRROR) or _url_problem(p["url"], True):
            out.append(f"{at}: url must be {MIRROR}<file name>, a file for build --files")
        if not SHA.match(str(p.get("sha256", ""))):
            out.append(f"{at}: sha256 must be 64 lower case hex digits")
        if not all(type(p.get(k)) is int and 0 < p[k] <= 4096 for k in ("width", "height")):
            out.append(f"{at}: width and height must be its pixels, at most 4096")
    mods = e.get("made_for", [])
    if not isinstance(mods, list) or "made_for" in e and (not mods or kind != "pack" or e.get("team") is not True):
        out.append(f"{where}: made_for must be a list of the Factorio mods one of the team's model packs is for")
        mods = []
    for i, m in enumerate(mods):
        if not isinstance(m, dict) or not all(isinstance(m.get(k), str) and m[k].strip() == m[k] and 0 < len(m[k]) <= 100 for k in ("mod", "title", "author", "licence")):
            out.append(f"{where}: made_for {i + 1} must have the mod's name on the mod portal (mod), its title, author and licence")
    if "zenith_min" in e and (not mods or not isinstance(e["zenith_min"], str) or not VERSION.match(e["zenith_min"])):
        out.append(f"{where}: zenith_min must be a version (1.2.3) and stands beside made_for; elsewhere it is each version's own")
    versions = e.get("versions")
    if not isinstance(versions, list) or not versions and not mods:
        out.append(f"{where}: versions is empty")
        versions = []
    elif versions and mods:
        out.append(f"{where}: versions must be [] beside made_for: the launcher takes them from the releases of Zenith-Mod-Models")
    for i, v in enumerate(versions):
        _check_version(v, f"{where}: version {v.get('version', i + 1) if isinstance(v, dict) else i + 1}", out)
    keys = [version_key(v["version"]) for v in versions if isinstance(v, dict) and VERSION.match(str(v.get("version", "")))]
    if any(a == b for a, b in zip(keys, keys[1:])) or len(set(keys)) != len(keys):
        out.append(f"{where}: a version is listed twice")
    elif keys != sorted(keys, reverse=True):
        out.append(f"{where}: versions must be newest first")
    return out


def read_news(path: pathlib.Path) -> dict:
    """A news file: `title:`, `date:` and optionally `url:` lines, a line `---`, then the text (markdown)."""
    text = path.read_text(encoding="utf-8").replace("\r\n", "\n")
    head, sep, body = text.partition("\n---\n")
    item = {"id": path.stem, "title": "", "date": "", "url": "", "body": body.strip()}
    for line in head.split("\n"):
        key, colon, value = line.partition(":")
        if colon and key.strip() in ("title", "date", "url"):
            item[key.strip()] = value.strip()
    if not sep:
        item["body"] = ""
    return item


def check_news(item: dict) -> list[str]:
    where = f"news/{item['id']}.md"
    out = []
    if not NEWS.match(item["id"]):
        out.append(f"{where}: the name must be <three digits>-<words>.md")
    for key in ("title", "body"):
        if not item[key]:
            out.append(f"{where}: {key} is missing")
    if not DATE.match(item["date"]):
        out.append(f"{where}: date must be YYYY-MM-DD")
    if item["url"] and _url_problem(item["url"], False):
        out.append(f"{where}: url {_url_problem(item['url'], False)}")
    return out


def load(entries: pathlib.Path) -> tuple[dict, list[str]]:
    """The catalogue's sources as one catalogue (not signed, urls as written), and everything wrong with them."""
    problems: list[str] = []
    found: dict[str, list] = {"addons": [], "packs": [], "news": []}
    seen: dict[str, str] = {}
    for kind, folder in KINDS.items():
        for path in sorted((entries / folder).glob("*.json")):
            try:
                e = read_json(path)
            except HubError as err:
                problems.append(f"{folder}/{err}")
                continue
            problems += check_entry(e, kind, path.stem)
            key = f"{kind}:{path.stem.replace('-', '_')}"  # Zenith takes - and _ for the same (addon_loader.gd same_id)
            if key in seen:
                problems.append(f"{folder}/{path.name}: the same id as {seen[key]}")
            seen[key] = path.name
            found[folder].append(e)
    for path in sorted((entries / "news").glob("*.md"), reverse=True):
        item = read_news(path)
        problems += check_news(item)
        found["news"].append({k: v for k, v in item.items() if v})
    try:
        meta = read_json(entries / "meta.json")
    except HubError as err:
        return {}, problems + [str(err)]
    serial = meta.get("serial") if isinstance(meta, dict) else None
    if not isinstance(serial, int) or isinstance(serial, bool) or serial < 1:
        problems.append("meta.json: serial must be a whole number from 1")
    launcher = meta.get("launcher", {}) if isinstance(meta, dict) else {}
    if launcher:
        if not isinstance(launcher, dict) or not VERSION.match(str(launcher.get("version", ""))) or _url_problem(launcher.get("url"), False):
            problems.append("meta.json: launcher must be {} or have a version and an https url")
    if problems:
        return {}, problems
    dates = [v["released"] for k in KINDS.values() for e in found[k] for v in e["versions"]] + [n["date"] for n in found["news"]]
    return {"schema": SCHEMA, "serial": serial, "generated": max(dates, default="1970-01-01") + "T00:00:00Z",
            "launcher": launcher, **found}, []


def load_or_fail(entries: pathlib.Path) -> dict:
    catalog, problems = load(entries)
    if problems:
        raise HubError("the entries aren't right:\n  " + "\n  ".join(problems))
    return catalog


# --- inspect --------------------------------------------------------------------------------------------------------

def safe_name(name: str) -> str:
    """Why a path inside a zip can't be unpacked safely, or ""."""
    if name == "" or "\0" in name or any(ord(c) < 32 for c in name):
        return "has an empty name or control characters"
    if "\\" in name:
        return "has a backslash"
    if name.startswith("/") or ":" in name:
        return "is an absolute path or has a colon"
    for part in name.rstrip("/").split("/"):
        if part in ("", ".", ".."):
            return "leaves its folder"
        if part != part.rstrip(". "):
            return "ends in a dot or space, which Windows drops"
        if re.match(r"(con|prn|aux|nul|com\d|lpt\d)(\.|$)", part, re.I):
            return "is a name Windows keeps for itself"
    return ""


def sha256_of(path: pathlib.Path) -> str:
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def factorio_data(given: str) -> pathlib.Path:
    folder = pathlib.Path(given)
    for data in (folder, folder / "data"):
        if (data / "base" / "info.json").is_file():
            return data
    raise HubError(f"{given} isn't a Factorio install (no data/base/info.json)")


def _sizes(data: pathlib.Path) -> dict[int, list[pathlib.Path]]:
    out: dict[int, list[pathlib.Path]] = {}
    for root, _dirs, files in os.walk(data):
        for f in files:
            path = pathlib.Path(root, f)
            size = path.stat().st_size
            if size >= MIN_COPY:
                out.setdefault(size, []).append(path)
    return out


def scan_script(name: str, text: str) -> list[str]:
    """The lines of a script a reviewer should read first."""
    out = []
    for n, line in enumerate(text.splitlines(), 1):
        code = line.strip()
        if code.startswith("#") or not code:
            continue
        why = [w for rx, w in WATCHED if re.search(rx, code)]
        if FILES.search(code) and "user://" not in code and "res://" not in code:
            why.append("reads or writes files (check the path)")
        if len(code) > 1000:
            why.append("a very long line: hidden or packed code?")
        if why:
            out.append(f"{name}:{n}: {'; '.join(why)}\n      {code[:160]}")
    return out


def inspect(path: pathlib.Path, kind: str = "", factorio: pathlib.Path | None = None) -> dict:
    """{kind, refused: [...], look: [...], manifest, block}. Nothing is unpacked to disk."""
    out: dict = {"kind": kind, "refused": [], "look": [], "manifest": {}, "block": {}}
    refused, look = out["refused"], out["look"]
    try:
        archive = zipfile.ZipFile(path)
    except (OSError, zipfile.BadZipFile) as err:
        refused.append(f"not a readable zip ({err})")
        return out
    with archive:
        infos = archive.infolist()
        files = [i for i in infos if not i.is_dir()]
        lower: dict[str, str] = {}
        for i in infos:
            why = safe_name(i.orig_filename.rstrip("/") if i.is_dir() else i.orig_filename)
            if why:
                refused.append(f"the name {i.orig_filename!r} {why}")
            if stat.S_ISLNK(i.external_attr >> 16):
                refused.append(f"{i.filename} is a link")
            if i.flag_bits & 1:
                refused.append(f"{i.filename} has a password")
            if not i.is_dir():
                if i.filename.lower() in lower:
                    refused.append(f"{i.filename} and {lower[i.filename.lower()]} are one file on Windows")
                lower[i.filename.lower()] = i.filename
        if not kind:
            kind = "addon" if any(re.fullmatch(r"([^/]+/)?addon\.json", n) for n in lower) else "pack"
            out["kind"] = kind
        total = sum(i.file_size for i in files)
        packed = max(1, sum(i.compress_size for i in files))
        if len(files) > MAX_FILES:
            refused.append(f"{len(files)} files; at most {MAX_FILES}")
        if total > MAX_UNPACKED[kind]:
            refused.append(f"{total >> 20} MB unpacked; at most {MAX_UNPACKED[kind] >> 20} MB")
        if total > RATIO_FROM and total / packed > MAX_RATIO:
            refused.append(f"unpacks to {total // packed} times its size: a zip bomb")
        if refused:  # not safe to read further
            return out
        name = "addon.json" if kind == "addon" else "pack.json"
        # Zenith reads addon.json by exactly that name, pack.json in any case.
        manifests = sorted((n for n in lower.values() if re.fullmatch(rf"([^/]+/)?{re.escape(name)}", n if kind == "addon" else n.lower())), key=len)
        if not manifests:
            refused.append(f"no {name} at its top or one folder down")
        else:
            try:
                m = json.loads(archive.read(manifests[0]).decode("utf-8-sig"))
                if not isinstance(m, dict):
                    raise ValueError("not an object")
                out["manifest"] = m
                _check_manifest(m, kind, manifests[0], set(lower.values()), refused)
            except (ValueError, zipfile.BadZipFile) as err:
                refused.append(f"{manifests[0]} can't be read ({err})")
        if not any(re.search(r"(^|/)(licen[cs]e|copying)[^/]*$", n) for n in lower):
            look.append("no licence file in the zip")
        sizes = _sizes(factorio) if factorio else {}
        hashes: dict[pathlib.Path, str] = {}
        for i in files:
            digest = hashlib.sha256()
            head = b""
            try:
                with archive.open(i) as f:
                    while chunk := f.read(1 << 20):
                        head = head or chunk[:8]
                        digest.update(chunk)
            except (zipfile.BadZipFile, OSError, EOFError, RuntimeError, NotImplementedError) as err:
                refused.append(f"{i.filename} can't be read ({err})")
                continue
            what = next((w for magic, w in MAGIC if head.startswith(magic)), "")
            if what or pathlib.PurePosixPath(i.filename.lower()).suffix in PROGRAMS:
                line = f"PROGRAM OR LIBRARY: {i.filename} ({what or 'by its name'}, {i.file_size} bytes)"
                (refused if kind == "pack" else look).append(line)
            if kind == "pack" and i.filename.lower().endswith((".gd", ".tscn", ".scn", ".tres", ".res", ".gdshader")):
                refused.append(f"{i.filename}: a pack is models, pictures and sounds, never code or Godot scenes")
            if kind == "addon" and i.filename.lower().endswith((".tscn", ".tres")) and b"GDScript" in archive.read(i):
                look.append(f"{i.filename} has a script inside it: read it")
            if kind == "addon" and i.filename.lower().endswith(".gd"):
                look += scan_script(i.filename, archive.read(i).decode("utf-8", "replace"))
            for there in sizes.get(i.file_size, []):
                if there not in hashes:
                    hashes[there] = sha256_of(there)
                if hashes[there] == digest.hexdigest():
                    refused.append(f"{i.filename} is a copy of Factorio's {there.relative_to(factorio).as_posix()}")
                    break
    if not factorio:
        look.append("not compared with Factorio's files: give --factorio")
    m = out["manifest"]
    out["block"] = {"version": str(m.get("version", "")), "url": f"{MIRROR}{path.name}", "sha256": sha256_of(path),
                    "size": path.stat().st_size, "released": "YYYY-MM-DD", "zenith_min": "0.3.3",
                    **({"api": m["api"]} if kind == "addon" and "api" in m else {}), "changes": ""}
    return out


def _check_manifest(m: dict, kind: str, at: str, names: set[str], refused: list[str]) -> None:
    if not VERSION.match(str(m.get("version", ""))):
        refused.append(f"{at}: version must look like 1.2.3")
    if not str(m.get("name", "")).strip():
        refused.append(f"{at}: name is missing")
    if kind == "pack":
        if not str(m.get("licence", m.get("license", ""))).strip():  # Zenith reads both spellings
            refused.append(f"{at}: licence is missing")
        return
    if not ID.match(str(m.get("id", ""))):
        refused.append(f"{at}: id must be lower case letters, digits, - and _")
    if isinstance(m.get("api"), bool) or not isinstance(m.get("api"), (int, float)) or m["api"] <= 0:
        refused.append(f"{at}: api must be the add-on API level it needs")
    if m.get("native_entry"):
        return
    entry = at.removesuffix("addon.json") + str(m.get("entry", ""))
    if not entry.endswith(".gd") or entry not in names:
        refused.append(f"{at}: its entry script {m.get('entry', '')!r} isn't in the zip")


def print_inspection(path: pathlib.Path, r: dict) -> None:
    m = r["manifest"]
    print(f"{path.name}: {'an add-on' if r['kind'] == 'addon' else 'a model pack'}")
    for key in ("id", "name", "version", "api", "author", "licence", "license", "dependencies", "description"):
        if key in m:
            print(f"  {key}: {m[key]}")
    for title, lines in (("REFUSED", r["refused"]), ("LOOK AT", r["look"])):
        if lines:
            print(f"\n{title}")
            for line in lines:
                print(f"  - {line}")
    if r["block"] and not r["refused"]:
        print("\nThe version block for its entry (put the date and what changed in; the url as it is hosted):\n")
        print(json.dumps(r["block"], indent=2, ensure_ascii=False))


# --- keys and signing -----------------------------------------------------------------------------------------------

def find_godot(given: str = "") -> str:
    for candidate in (given, os.environ.get("GODOT", ""), shutil.which("godot") or ""):
        if candidate and pathlib.Path(candidate).is_file():
            return candidate
    raise HubError("Godot 4.8 is needed for the signature: give --godot <its program> or set GODOT")


def run_sign(godot: str, *args: str) -> None:
    """sign.gd in a small project of its own, so nothing is written beside the hub's files."""
    with tempfile.TemporaryDirectory(prefix="zenith-hub-") as tmp:
        project = pathlib.Path(tmp)
        (project / "project.godot").write_text('config_version=5\n[application]\nconfig/name="Zenith hub signing"\n', encoding="utf-8")
        shutil.copyfile(HUB / "sign.gd", project / "sign.gd")
        done = subprocess.run([godot, "--headless", "--audio-driver", "Dummy", "--path", str(project),
                               "--log-file", str(project / "sign.log"), "-s", "res://sign.gd", "--", *args],
                              capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=300, stdin=subprocess.DEVNULL)
    if done.returncode != 0:
        said = [line for line in (done.stderr + done.stdout).splitlines() if "sign.gd:" in line]
        raise HubError(said[0] if said else f"Godot ended with {done.returncode}")


def in_repository(folder: pathlib.Path) -> bool:
    """Whether a file made in `folder` could be committed: inside a git work tree and not ignored there."""
    base = folder.resolve()
    while not base.is_dir():
        base = base.parent
    inside = subprocess.run(["git", "-C", str(base), "rev-parse", "--is-inside-work-tree"], capture_output=True, text=True)
    if inside.returncode != 0 or inside.stdout.strip() != "true":
        return False
    ignored = subprocess.run(["git", "-C", str(base), "check-ignore", "-q", str(folder.resolve() / PRIVATE)], capture_output=True)
    return ignored.returncode != 0


PRIVATE = "zenith-catalog-private.pem"
PUBLIC = "catalog_key.pub"


def keygen(folder: pathlib.Path, godot: str, bits: int = 4096) -> None:
    if in_repository(folder):
        raise HubError(f"{folder} is inside a repository: a private key there could be committed. Choose a folder outside it.")
    private, public = folder / PRIVATE, folder / PUBLIC
    if private.exists() or public.exists():
        raise HubError(f"{folder} already has a key; it is never replaced")
    folder.mkdir(parents=True, exist_ok=True)
    run_sign(godot, "keygen", str(private.resolve()), str(public.resolve()), str(bits))
    if os.name == "posix":
        private.chmod(0o600)
    print(f"Made {private}\n  Keep it on this PC and one offline copy. Never send it, never put it on the server.")
    print(f"Made {public}\n  Copy it to launcher/app/data/{PUBLIC} and release a launcher with it.")


# --- build ----------------------------------------------------------------------------------------------------------

INDEX = """<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Zenith's community catalogue</title>
<style>
body {{ background: #191819; color: #fff; font: 16px/1.5 system-ui, sans-serif; max-width: 46rem; margin: 3rem auto; padding: 0 1rem }}
h1, h2 {{ color: #ffe6c0 }} a {{ color: #80ccff }} li {{ margin: .4rem 0 }}
</style>
</head>
<body>
<h1>Zenith's community catalogue</h1>
<p>This is the list of add-ons and model packs the Zenith launcher shows. Zenith is a free, open-source 3D client for
Factorio; it isn't made or endorsed by Wube Software. To install something from here, use the launcher.</p>
<p>The list is <a href="v1/catalog.json">v1/catalog.json</a>, signed in v1/catalog.json.sig. Nothing here needs an account,
sets a cookie or runs a script.</p>
<h2>Add-ons</h2>
{addons}
<h2>Model packs</h2>
{packs}
<p><a href="https://github.com/Zenith-3D-Team/Zenith">Zenith on GitHub</a></p>
</body>
</html>
"""


def credit_html(e: dict) -> str:
    """Whose the mods are that an entry's models are for, and that these aren't official; "" for any other entry."""
    if not e.get("made_for"):
        return ""
    mods = ", ".join(f'<a href="https://mods.factorio.com/mod/{urllib.parse.quote(m["mod"], safe="")}">{html.escape(m["title"])}</a> by '
                     f'{html.escape(m["author"])}' for m in e["made_for"])
    return f" Unofficial placeholder, not made or endorsed by the mod's author. Made for {mods}."


def index_html(catalog: dict) -> bytes:
    def items(entries: list[dict]) -> str:
        if not entries:
            return "<p>None yet.</p>"
        rows = [f'<li><a href="{html.escape(e["homepage"])}">{html.escape(e["name"])}</a> {html.escape(e["versions"][0]["version"] if e["versions"] else "(not released yet)")}, '
                f'by {html.escape(e["author"])}: {html.escape(e["summary"])}{credit_html(e)}</li>' for e in entries]
        return "<ul>\n" + "\n".join(rows) + "\n</ul>"
    return INDEX.format(addons=items(catalog["addons"]), packs=items(catalog["packs"])).encode("utf-8")


def mirror(catalog: dict, files: pathlib.Path | None, base_url: str) -> list[tuple[pathlib.Path, str]]:
    """Points every file found in `files` (by its SHA-256) at this host; [(file, path in the output)]."""
    have = {sha256_of(p): p for p in sorted(files.rglob("*")) if p.is_file()} if files else {}
    copies: dict[str, pathlib.Path] = {}
    for e in catalog["addons"] + catalog["packs"]:
        for item in e["versions"] + e["pictures"]:
            path = have.get(item["sha256"])
            if path is None:
                if item["url"].startswith(MIRROR):
                    raise HubError(f"{e['id']}: {item['url'][len(MIRROR):]} (sha256 {item['sha256'][:12]}...) isn't in the --files folder")
                continue
            name = item["url"][len(MIRROR):] if item["url"].startswith(MIRROR) else urllib.parse.unquote(item["url"].rsplit("/", 1)[-1])
            if safe_name(name) or "/" in name:
                raise HubError(f"{e['id']}: {name!r} can't be a file's name on the host")
            rel = f"files/{item['sha256']}/{name}"
            item["url"] = f"{base_url}/{urllib.parse.quote(rel)}"
            copies[rel] = path
    return sorted(((p, rel) for rel, p in copies.items()), key=lambda c: c[1])


def refuse_same_serial(old_file: pathlib.Path, catalog: dict) -> None:
    """A launcher ignores a changed catalogue whose serial didn't go up, so that is never written."""
    if not old_file.is_file():
        return
    old = read_json(old_file)
    if isinstance(old, dict) and old != catalog and int(old.get("serial", 0)) >= catalog["serial"]:
        raise HubError(f"{old_file.name} already has serial {old['serial']} with other contents: raise serial in entries/meta.json")


def write_if_new(path: pathlib.Path, data: bytes) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(path.name + ".new")
    tmp.write_bytes(data)
    os.replace(tmp, path)


def build(entries: pathlib.Path, out: pathlib.Path, key: pathlib.Path | None = None, godot: str = "",
          files: pathlib.Path | None = None, base_url: str = "", generated: str = "") -> dict:
    catalog = load_or_fail(entries)
    if generated:
        catalog["generated"] = generated
    base_url = base_url.rstrip("/")
    if files and (_url_problem(base_url, False) and not re.match(r"http://127\.0\.0\.1:\d+$", base_url)):
        raise HubError("--files needs --base-url, the https address the output will be at")
    copies = mirror(catalog, files, base_url)
    refuse_same_serial(out / "v1" / "catalog.json", catalog)
    data = dump(catalog)
    digest = hashlib.sha256(data).hexdigest()
    named = f"catalog-{digest[:16]}.json"
    # In the order they matter to somebody asking meanwhile: files, the catalogue under its own name, and last the
    # signature, the one file that says which catalogue is the current one.
    for path, rel in copies:
        target = out / rel
        if not target.is_file() or sha256_of(target) != rel.split("/")[1]:
            write_if_new(target, path.read_bytes())
    write_if_new(out / "index.html", index_html(catalog))
    write_if_new(out / "v1" / named, data)
    write_if_new(out / "v1" / "catalog.json", data)
    if key:
        with tempfile.TemporaryDirectory(prefix="zenith-hub-") as tmp:
            signature, public = pathlib.Path(tmp, "sig"), pathlib.Path(tmp, "pub")
            target = str((out / "v1" / named).resolve())
            run_sign(godot, "sign", str(key.resolve()), target, str(signature))
            run_sign(godot, "public", str(key.resolve()), str(public))
            run_sign(godot, "verify", str(public), target, str(signature))
            envelope = {"schema": SCHEMA, "file": named, "sha256": digest, "signature": signature.read_text(encoding="ascii").strip()}
        write_if_new(out / "v1" / "catalog.json.sig", dump(envelope))
    return catalog


def shipped(entries: pathlib.Path) -> dict:
    """The catalogue the launcher carries: without pictures, which come from the host."""
    catalog = load_or_fail(entries)
    for e in catalog["addons"] + catalog["packs"]:
        e["pictures"] = []
    if any(v["url"].startswith(MIRROR) for e in catalog["addons"] + catalog["packs"] for v in e["versions"]):
        raise HubError("an entry's file is only on the host (mirror:): take the built catalogue, v1/catalog.json, for the launcher instead")
    return catalog


def ship(entries: pathlib.Path = ENTRIES, target: pathlib.Path = SHIPPED) -> None:
    catalog = shipped(entries)
    refuse_same_serial(target, catalog)
    write_if_new(target, dump(catalog))


# --- serve ----------------------------------------------------------------------------------------------------------

class Quiet(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *args: object) -> None:
        pass

    def end_headers(self) -> None:
        self.send_header("Cache-Control", "no-store")
        super().end_headers()


def serve(folder: pathlib.Path, port: int) -> http.server.ThreadingHTTPServer:
    return http.server.ThreadingHTTPServer(("127.0.0.1", port), functools.partial(Quiet, directory=str(folder)))


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--entries", type=pathlib.Path, default=ENTRIES, help=argparse.SUPPRESS)
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("check")
    p = sub.add_parser("inspect")
    p.add_argument("zip", type=pathlib.Path)
    p.add_argument("--kind", choices=list(KINDS), default="")
    p.add_argument("--factorio", default="")
    p = sub.add_parser("keygen")
    p.add_argument("folder", type=pathlib.Path)
    p.add_argument("--godot", default="")
    p = sub.add_parser("build")
    p.add_argument("--out", type=pathlib.Path, required=True)
    p.add_argument("--key", type=pathlib.Path)
    p.add_argument("--files", type=pathlib.Path, help="a folder with the zips and pictures this host carries itself")
    p.add_argument("--base-url", default="", help="the address the output will be at")
    p.add_argument("--generated", default="", help="instead of the newest release's date: 2030-01-31T12:00:00Z")
    p.add_argument("--godot", default="")
    sub.add_parser("ship")
    p = sub.add_parser("serve")
    p.add_argument("folder", type=pathlib.Path)
    p.add_argument("--port", type=int, default=35590)
    a = parser.parse_args(argv)
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    try:
        if a.command == "check":
            c = load_or_fail(a.entries)
            print(f"{len(c['addons'])} add-ons, {len(c['packs'])} model packs, {len(c['news'])} news items, serial {c['serial']}: all right")
        elif a.command == "inspect":
            r = inspect(a.zip, a.kind, factorio_data(a.factorio) if a.factorio else None)
            print_inspection(a.zip, r)
            return 1 if r["refused"] else 0
        elif a.command == "keygen":
            keygen(a.folder, find_godot(a.godot))
        elif a.command == "build":
            c = build(a.entries, a.out, a.key, find_godot(a.godot) if a.key else "", a.files, a.base_url, a.generated)
            print(f"Built serial {c['serial']} in {a.out}" + ("" if a.key else ". Not signed: a launcher won't take it without --key."))
        elif a.command == "ship":
            ship(a.entries)
            print(f"Wrote {SHIPPED}")
        elif a.command == "serve":
            server = serve(a.folder, a.port)
            print(f"http://127.0.0.1:{server.server_port}/v1/catalog.json (Ctrl+C stops it)", flush=True)
            try:
                server.serve_forever()
            except KeyboardInterrupt:
                pass
    except HubError as err:
        print(f"hub.py: {err}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
