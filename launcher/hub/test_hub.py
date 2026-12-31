"""hub.py's tests: python launcher/hub/test_hub.py. Those that sign need Godot 4.8 ($GODOT); without it they are skipped."""

from __future__ import annotations

import base64
import contextlib
import copy
import io
import json
import pathlib
import stat
import subprocess
import sys
import tempfile
import threading
import unittest
import urllib.request
import zipfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import hub  # noqa: E402

GOOD = hub.read_json(hub.ENTRIES / "addons" / "cinematic-camera.json")
try:
    GODOT = hub.find_godot()
except hub.HubError:
    GODOT = ""


def manifest(**more: object) -> str:
    return json.dumps({"id": "good", "name": "Good", "version": "1.0.0", "api": 1.7, "entry": "main.gd", **more})


class Scratch(unittest.TestCase):
    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory(prefix="zenith-hub-test-")
        self.addCleanup(tmp.cleanup)
        self.dir = pathlib.Path(tmp.name)

    def entries(self, addons: dict | None = None, packs: dict | None = None, serial: int = 1) -> pathlib.Path:
        root = self.dir / "entries"
        for name, some in (("addons", addons or {}), ("packs", packs or {}), ("news", {})):
            (root / name).mkdir(parents=True, exist_ok=True)
            for stem, e in some.items():
                (root / name / f"{stem}.json").write_bytes(hub.dump(e))
        (root / "meta.json").write_text(json.dumps({"serial": serial, "launcher": {}}), encoding="utf-8")
        return root

    def zip(self, files: dict[str, bytes | str], name: str = "x.zip") -> pathlib.Path:
        path = self.dir / name
        with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
            for n, body in files.items():
                z.writestr(n, body)
        return path


class Entries(Scratch):
    def problems(self, **change: object) -> str:
        e = copy.deepcopy(GOOD)
        for key, value in change.items():
            if value is None:
                e.pop(key)
            else:
                e[key] = value
        return "\n".join(hub.check_entry(e, e.get("kind") if e.get("kind") in hub.KINDS else "addon", "cinematic-camera"))

    def version(self, **change: object) -> str:
        return self.problems(versions=[{**GOOD["versions"][0], **change}])

    def test_the_repositorys_entries(self) -> None:
        catalog, problems = hub.load(hub.ENTRIES)
        self.assertEqual(problems, [])
        self.assertTrue(all(e["team"] for e in catalog["addons"]))

    def test_the_launchers_copy_is_current(self) -> None:
        shipped = hub.SHIPPED.read_bytes().replace(b"\r\n", b"\n")
        self.assertEqual(shipped, hub.dump(hub.shipped(hub.ENTRIES)), "run: python launcher/hub/hub.py ship")

    def test_what_is_refused(self) -> None:
        self.assertEqual(self.problems(), "")
        for said, wrong in {
            "licence is missing": self.problems(licence=None),
            "doesn't allow": self.problems(licence="All rights reserved"),
            "isn't the file's name": self.problems(id="other"),
            "id must be": self.problems(id="Bad Id"),
            "must start with https://": self.version(url="http://example.org/a.zip"),
            "64 lower case hex": self.version(sha256="ABC"),
            "zenith_max \"x\"": self.version(zenith_max="x"),
            "size must be": self.version(size=0),
            "released must be": self.version(released="yesterday"),
            "versions is empty": self.problems(versions=[]),
            "made_for must be": self.problems(made_for=[]),
            "made_for 1 must have": self.problems(kind="pack", made_for=[{"mod": "cargo-ships", "title": "Cargo Ships", "licence": "MIT"}]),
            "one line": self.problems(summary="x" * 200),
            "team must be": self.problems(team=None),
            "team is for": self.problems(team=True, source="https://github.com/somebody/my-addon"),
            "lower case words": self.problems(tags=["Look"]),
            "width and height": self.problems(pictures=[{"url": "mirror:a.png", "sha256": "0" * 64}]),
            "must be mirror:": self.problems(pictures=[{"url": "https://example.org/a.png", "sha256": "0" * 64, "width": 1, "height": 1}]),
        }.items():
            self.assertIn(said, wrong)

    def test_models_for_a_mod(self) -> None:
        mods = [{"mod": "Flare Stack", "title": "Flare Stack", "author": "GotLag", "licence": "MIT"}]
        self.assertEqual(self.problems(kind="pack", made_for=mods, versions=[]), "")
        self.assertIn("versions must be []", self.problems(kind="pack", made_for=mods))
        self.assertEqual(self.problems(kind="pack", made_for=mods, versions=[], zenith_min="0.3.5"), "")
        for wrong in ("soon", "", [], 0.3):
            self.assertIn("zenith_min must be", self.problems(kind="pack", made_for=mods, versions=[], zenith_min=wrong))
        self.assertIn("zenith_min must be", self.problems(zenith_min="0.3.5"))
        entry = {**GOOD, "kind": "pack", "made_for": mods, "versions": []}
        page = hub.index_html({"addons": [], "packs": [entry]}).decode()
        for said in ("not released yet", "Unofficial placeholder", 'href="https://mods.factorio.com/mod/Flare%20Stack">Flare Stack</a> by GotLag'):
            self.assertIn(said, page)
        self.assertNotIn("Unofficial", hub.index_html({"addons": [GOOD], "packs": []}).decode())
        self.assertIn("made_for must be", self.problems(kind="pack", made_for=mods, team=False))
        self.assertIn("made_for must be", self.problems(made_for=mods))

    def test_versions_newest_first_and_once(self) -> None:
        v = GOOD["versions"][0]
        self.assertIn("newest first", self.problems(versions=[{**v, "version": "0.9.0"}, {**v, "version": "0.10.0"}]))
        self.assertIn("twice", self.problems(versions=[{**v, "version": "1.0"}, {**v, "version": "1.0.0"}]))
        self.assertEqual(self.problems(versions=[{**v, "version": "0.10.0"}, {**v, "version": "0.9.0"}]), "")

    def test_ids_zenith_takes_for_the_same(self) -> None:
        both = {n: {**GOOD, "id": n} for n in ("a-b", "a_b")}
        self.assertIn("the same id", "\n".join(hub.load(self.entries(both))[1]))

    def test_packs_zenith_has(self) -> None:
        self.assertIn("already have", "\n".join(hub.check_entry({**GOOD, "id": "zenith", "kind": "pack"}, "pack", "zenith")))

    def test_news(self) -> None:
        root = self.entries()
        (root / "news" / "001-first.md").write_text("title: First\ndate: 2030-02-03\n---\nHello.\n", encoding="utf-8")
        catalog, problems = hub.load(root)
        self.assertEqual(problems, [])
        self.assertEqual(catalog["news"], [{"id": "001-first", "title": "First", "date": "2030-02-03", "body": "Hello."}])
        self.assertEqual(catalog["generated"], "2030-02-03T00:00:00Z")
        (root / "news" / "2-x.md").write_text("title: x\n", encoding="utf-8")
        self.assertEqual(len(hub.load(root)[1]), 3)


class Inspect(Scratch):
    def refused(self, files: dict[str, bytes | str], kind: str = "", factorio: pathlib.Path | None = None) -> str:
        return "\n".join(hub.inspect(self.zip(files), kind, factorio)["refused"])

    def test_a_good_addon(self) -> None:
        path = self.zip({"good/addon.json": manifest(), "good/main.gd": "extends Node\n", "good/LICENSE": "x"})
        r = hub.inspect(path)
        self.assertEqual((r["kind"], r["refused"]), ("addon", []))
        self.assertEqual((r["block"]["version"], r["block"]["size"], r["block"]["sha256"]), ("1.0.0", path.stat().st_size, hub.sha256_of(path)))

    def test_names(self) -> None:
        for name in ("../x.gd", "a/../../x", "/x", "C:/x", "a\\b", "a/con.txt", "a./b"):
            info = zipfile.ZipInfo("placeholder")
            info.filename = info.orig_filename = name
            path = self.dir / "names.zip"
            with zipfile.ZipFile(path, "w") as z:
                z.writestr("addon.json", manifest())
                z.writestr("main.gd", "")
                z.writestr(info, "x")
            self.assertTrue(hub.inspect(path)["refused"], name)

    def test_links_and_bombs(self) -> None:
        link = zipfile.ZipInfo("link")
        link.external_attr = (stat.S_IFLNK | 0o777) << 16
        path = self.dir / "link.zip"
        with zipfile.ZipFile(path, "w") as z:
            z.writestr(link, "/etc/passwd")
        self.assertIn("is a link", "\n".join(hub.inspect(path)["refused"]))
        self.assertIn("zip bomb", self.refused({"a.glb": b"\0" * (20 << 20)}))

    def test_manifest(self) -> None:
        self.assertIn("no addon.json", self.refused({"a/b/addon.json": manifest()}, "addon"))
        self.assertIn("entry script", self.refused({"addon.json": manifest()}))
        self.assertIn("id must be", self.refused({"addon.json": manifest(id="Bad"), "main.gd": ""}))
        self.assertIn("can't be read", self.refused({"addon.json": "{", "main.gd": ""}))
        self.assertIn("licence is missing", self.refused({"pack.json": '{"name": "P", "version": "1.0"}', "a.glb": "x"}))

    def test_programs(self) -> None:
        files = {"addon.json": manifest(), "main.gd": "", "lib/x.dll": "MZ", "hidden.txt": b"\x7fELF"}
        look = "\n".join(hub.inspect(self.zip(files))["look"])
        self.assertIn("lib/x.dll", look)
        self.assertIn("hidden.txt", look)
        pack = {"pack.json": '{"name": "P", "version": "1.0", "licence": "CC0"}', "a.glb": "x"}
        self.assertEqual(self.refused(pack), "")
        self.assertEqual(self.refused({"pack.json": pack["pack.json"].replace("licence", "license"), "a.glb": "x"}), "")
        self.assertIn("PROGRAM", self.refused({**pack, "x.exe": "MZ"}))
        self.assertIn("never code", self.refused({**pack, "x.gd": "extends Node"}))

    def test_scripts(self) -> None:
        said = hub.scan_script("m.gd", "\n".join([
            'OS.execute("cmd", [])', "var h := HTTPRequest.new()", 'FileAccess.open("C:/x", FileAccess.READ)',
            'FileAccess.open("user://x", FileAccess.READ)', "# OS.execute", "var x := 1", 'OS.shell_open("https://example.org")']))
        self.assertEqual([line.split(":")[1] for line in said], ["1", "2", "3", "7"])

    def test_copies_of_factorios_files(self) -> None:
        data = self.dir / "factorio" / "data"
        (data / "base").mkdir(parents=True)
        (data / "base" / "info.json").write_text("{}", encoding="utf-8")
        (data / "base" / "icon.png").write_bytes(bytes(range(256)) * 8)
        (data / "base" / "blank.png").write_bytes(b"tiny")
        pack = {"pack.json": '{"name": "P", "version": "1.0", "licence": "CC0"}', "a.glb": "x", "blank.png": b"tiny"}
        found = hub.factorio_data(str(self.dir / "factorio"))
        self.assertEqual(self.refused(pack, "", found), "")
        self.assertIn("base/icon.png", self.refused({**pack, "mine.png": bytes(range(256)) * 8}, "", found))


class Build(Scratch):
    def tree(self, root: pathlib.Path) -> dict[str, bytes]:
        return {p.relative_to(root).as_posix(): p.read_bytes() for p in root.rglob("*") if p.is_file()}

    def test_same_input_same_files(self) -> None:
        for name in ("one", "two"):
            hub.build(hub.ENTRIES, self.dir / name)
        one = self.tree(self.dir / "one")
        self.assertEqual(one, self.tree(self.dir / "two"))
        self.assertIn("v1/catalog.json", one)
        self.assertIn(b"Cinematic camera", one["index.html"])

    def test_a_change_needs_a_higher_serial(self) -> None:
        out = self.dir / "out"
        hub.build(self.entries({"cinematic-camera": GOOD}), out)
        changed = {"cinematic-camera": {**GOOD, "summary": "Changed."}}
        with self.assertRaisesRegex(hub.HubError, "raise serial"):
            hub.build(self.entries(changed), out)
        hub.build(self.entries(changed, serial=2), out)
        self.assertEqual(json.loads((out / "v1" / "catalog.json").read_text(encoding="utf-8"))["serial"], 2)
        self.assertEqual(len(list((out / "v1").glob("catalog-*.json"))), 2, "the one before stays for whoever is reading it")

    def test_files_this_host_carries(self) -> None:
        path = self.zip({"addon.json": manifest(), "main.gd": ""}, "good_1.0.0.zip")
        sha = hub.sha256_of(path)
        e = {**GOOD, "id": "good", "versions": [{**GOOD["versions"][0], "version": "1.0.0", "url": "mirror:good_1.0.0.zip", "sha256": sha, "size": path.stat().st_size}]}
        root = self.entries({"good": e})
        with self.assertRaisesRegex(hub.HubError, "isn't in the --files folder"):
            hub.build(root, self.dir / "no")
        with self.assertRaisesRegex(hub.HubError, "--base-url"):
            hub.build(root, self.dir / "no", files=self.dir)
        out = self.dir / "out"
        catalog = hub.build(root, out, files=self.dir, base_url="https://hub.example.org/")
        self.assertEqual(catalog["addons"][0]["versions"][0]["url"], f"https://hub.example.org/files/{sha}/good_1.0.0.zip")
        self.assertEqual(hub.sha256_of(out / "files" / sha / "good_1.0.0.zip"), sha)

    def test_pictures_come_from_this_host_only(self) -> None:
        files = self.dir / "files"
        files.mkdir()
        (files / "one.png").write_bytes(b"picture")
        sha = hub.sha256_of(files / "one.png")
        e = {**GOOD, "pictures": [{"url": "mirror:one.png", "sha256": sha, "width": 4, "height": 3}]}
        root = self.entries({"cinematic-camera": e})
        built = hub.build(root, self.dir / "out", files=files, base_url="https://hub.example.org")
        self.assertEqual(built["addons"][0]["pictures"][0]["url"], f"https://hub.example.org/files/{sha}/one.png")
        self.assertEqual(built["addons"][0]["versions"], GOOD["versions"], "the add-on itself stays with its author")
        target = self.dir / "shipped.json"
        hub.ship(root, target)
        self.assertEqual(hub.read_json(target)["addons"][0]["pictures"], [])

    def test_served_on_this_pc(self) -> None:
        hub.build(hub.ENTRIES, self.dir / "out")
        server = hub.serve(self.dir / "out", 0)
        self.assertEqual(server.server_address[0], "127.0.0.1")
        threading.Thread(target=server.serve_forever, daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        with urllib.request.urlopen(f"http://127.0.0.1:{server.server_port}/v1/catalog.json", timeout=10) as r:
            self.assertEqual(json.load(r)["schema"], 1)


class Keys(Scratch):
    def test_no_key_in_a_repository(self) -> None:
        subprocess.run(["git", "init", "-q", str(self.dir)], check=True)
        with self.assertRaisesRegex(hub.HubError, "inside a repository"):
            hub.keygen(self.dir / "keys", "godot")
        (self.dir / ".gitignore").write_text("keys/\n", encoding="utf-8")
        self.assertFalse(hub.in_repository(self.dir / "keys"))
        self.assertTrue(hub.in_repository(hub.HUB))
        self.assertFalse(hub.in_repository(hub.HUB / "keys"), "launcher/.gitignore lists hub/keys/")

    @unittest.skipUnless(GODOT, "Godot 4.8 not found: set GODOT")
    def test_sign_and_verify(self) -> None:
        keys, out = self.dir / "keys", self.dir / "out"
        with contextlib.redirect_stdout(io.StringIO()):
            hub.keygen(keys, GODOT, 2048)
            with self.assertRaisesRegex(hub.HubError, "never replaced"):
                hub.keygen(keys, GODOT, 2048)
        public = keys / hub.PUBLIC
        self.assertIn("BEGIN PUBLIC KEY", public.read_text(encoding="ascii"))
        self.assertNotIn("PRIVATE", public.read_text(encoding="ascii"))
        hub.build(hub.ENTRIES, out, keys / hub.PRIVATE, GODOT)
        envelope = json.loads((out / "v1" / "catalog.json.sig").read_text(encoding="utf-8"))
        named = out / "v1" / envelope["file"]
        self.assertEqual(envelope["sha256"], hub.sha256_of(named))
        self.assertEqual(named.read_bytes(), (out / "v1" / "catalog.json").read_bytes())
        self.assertEqual(len(base64.b64decode(envelope["signature"])), 256)
        signature = self.dir / "sig"
        signature.write_text(envelope["signature"], encoding="ascii")
        hub.run_sign(GODOT, "verify", str(public), str(named), str(signature))
        named.write_bytes(named.read_bytes() + b" ")
        with self.assertRaisesRegex(hub.HubError, "doesn't match"):
            hub.run_sign(GODOT, "verify", str(public), str(named), str(signature))


if __name__ == "__main__":
    unittest.main(verbosity=1)
