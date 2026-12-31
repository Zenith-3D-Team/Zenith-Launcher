"""Tests of check.py's names, package_launcher.py and what of linux_trial.py runs anywhere: python launcher/tools/test_tools.py"""

from __future__ import annotations

import contextlib
import importlib.util
import io
import os
import pathlib
import struct
import subprocess
import sys
import tempfile
import time
import unittest
import urllib.request
import zipfile
import zlib
from unittest import mock

HERE = pathlib.Path(__file__).resolve().parent


def tool(name: str):
    """By its path: tools/ of the repository has a check.py too."""
    spec = importlib.util.spec_from_file_location("launcher_" + name, HERE / (name + ".py"))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


check, package, trial, leftovers = tool("check"), tool("package_launcher"), tool("linux_trial"), tool("leftovers")


class Scratch(unittest.TestCase):
    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory(prefix="zenith-tools-test-")
        self.addCleanup(tmp.cleanup)
        self.dir = pathlib.Path(tmp.name)

    def write(self, name: str, data: str | bytes) -> pathlib.Path:
        f = self.dir / name
        f.parent.mkdir(parents=True, exist_ok=True)
        f.write_bytes(data.encode() if isinstance(data, str) else data)
        return f


class Told(unittest.TestCase):
    """What a red run shows: the error that made it red, with its place, and not lost among the expected ones."""

    def test_error(self) -> None:
        bad = "SCRIPT ERROR: Invalid call. Nonexistent function 'data_dir (via call)' in base 'Nil'."
        out = f"ok    a\n{bad}\n   at: want (res://x.gd:46)\n   GDScript backtrace (most recent call first):\n       [0] want (res://x.gd:46)\nok    b\n{bad}\n3 passed, 0 failed"
        said = check.told(out, check.ERROR_LINE.findall(out)).splitlines()
        self.assertEqual(said, ["FAIL  2 error line(s) in the output that no test expects:", "FAIL    " + bad, "FAIL      at: want (res://x.gd:46)", "FAIL      [0] want (res://x.gd:46)"])


class Names(Scratch):
    def test_letters(self) -> None:
        self.write("assets/Logo.png", "")
        self.write("scripts/main.gd", 'const A := preload("res://assets/Logo.png")\nvar b := "res://assets/%s.png"\nvar c := "res://made/up.gd"\n')
        self.assertEqual(check.names_check(self.dir), (0, "3 passed, 0 failed"))
        self.write("scripts/page.gd", 'load("res://assets/logo.png")')
        code, said = check.names_check(self.dir)
        self.assertEqual(code, 1)
        self.assertIn("scripts/page.gd has res://assets/logo.png, and the file is assets/Logo.png", said)

    def test_folders_and_made_names(self) -> None:
        self.write("Assets/pages/play.svg", "")
        self.write("a.gd", 'load("res://assets/pages/%s.svg" % id)\nDirAccess.get_files_at("res://assets/pages")')
        self.assertEqual(check.names_check(self.dir)[1].count("FAIL"), 2)


class Leftovers(Scratch):
    def old(self, name: str, hours: float = 9) -> pathlib.Path:
        """A folder with a file two folders deep, all of it that old."""
        f = self.write(f"temp/{name}/removal_test/zenith/a.txt", "a")
        at = time.time() - hours * 3600
        for p in [f, *list(f.parents)[:3]]:
            os.utime(p, (at, at))
        return self.dir / "temp" / name

    def test_only_old_ones_of_ours(self) -> None:
        gone, half = self.old("zenith-launcher-check-a"), self.old("zl-b.going")
        stay = [self.old("zenith-launcher-check-c", 5), self.old("zenith-models"), self.old("Zenith"), self.old("my zl-notes")]
        busy = self.old("zl-d")  # its folder is old, and a check has just made something in it
        (busy / "removal_test/new.txt").write_text("")
        self.write("temp/zl-notes.txt", "a file")
        self.assertEqual(leftovers.tidy(self.dir / "temp"), 2)
        self.assertFalse(gone.exists() or half.exists())
        self.assertTrue(all((f / "removal_test/zenith/a.txt").exists() for f in [*stay, busy]))
        self.assertEqual(len(list((self.dir / "temp").iterdir())), 6)

    def test_what_a_link_leads_to_stays(self) -> None:
        import safe_delete

        world = self.write("player/saves/world.zip", "a world")
        for p in (world, world.parent):
            os.utime(p, (1, 1))
        old = self.old("zenith-launcher-check-a")
        safe_delete.make_link(old / "removal_test/zenith/link", world.parent)
        safe_delete.make_link(self.dir / "temp/zl-link", world.parent)  # and one that is itself named like ours
        os.utime(old / "removal_test/zenith", (1, 1))
        self.assertEqual(leftovers.tidy(self.dir / "temp"), 1)
        self.assertFalse(old.exists())
        self.assertEqual(world.read_text(), "a world")
        self.assertTrue((self.dir / "temp/zl-link").exists())
        safe_delete.remove_link(self.dir / "temp/zl-link")

    @unittest.skipUnless(os.name == "nt", "elsewhere a folder in use can be renamed")
    def test_one_in_use_stays_whole(self) -> None:
        self.write("temp/zl-a/a first one.txt", "")
        old = self.old("zl-a")
        os.utime(old / "a first one.txt", (1, 1))
        with (old / "a first one.txt").open():
            self.assertEqual(leftovers.tidy(self.dir / "temp"), 0)
            self.assertTrue((old / "removal_test/zenith/a.txt").exists() and (old / "a first one.txt").exists())
        self.assertEqual(leftovers.tidy(self.dir / "temp"), 1)


def elf(machine: int = 62, glibc: bytes = b"GLIBC_2.34", end: bytes = b"GDPC") -> bytes:
    return b"\x7fELF" + b"\x02\x01\x01" + b"\0" * 9 + struct.pack("<HH", 3, machine) + b"\0" * 40 + b"\0GLIBC_2.2.5\0" + glibc + b"\0" + end


class Package(Scratch):
    def test_plain(self) -> None:
        """The zip for new players: a folder without a number, the same files with the same rights."""
        out = self.zip({"Zenith-Launcher.x86_64": (elf(), 0o755), "README.txt": (b"a", 0o644)})
        before = out.read_bytes()
        with mock.patch.object(package, "scan", return_value=True):
            new = package.plain(out)
        self.assertEqual((new.name, out.read_bytes()), ("Zenith-Launcher-linux.zip", before))
        with zipfile.ZipFile(out) as a, zipfile.ZipFile(new) as b:
            self.assertEqual({i.filename.split("/")[0] for i in b.infolist()}, {"Zenith-Launcher"})
            self.assertEqual([(i.filename.split("/", 1)[1], i.external_attr, i.create_system, a.read(i)) for i in a.infolist()],
                             [(i.filename.split("/", 1)[1], i.external_attr, i.create_system, b.read(i)) for i in b.infolist()])
        with mock.patch.object(package, "scan", return_value=False), self.assertRaises(SystemExit):
            package.plain(out)
        self.assertFalse(new.exists())
        with self.assertRaises(SystemExit):
            package.plain(out.rename(self.dir / "other.zip"))

    def zip(self, files: dict[str, tuple[bytes, int]], system: int = 3, top: str = "Zenith-Launcher-0.3.0/", platform: str = "linux", listed: bool = True) -> pathlib.Path:
        out = self.dir / f"Zenith-Launcher-0.3.0-{platform}.zip"
        with zipfile.ZipFile(out, "w") as z:
            for name, (data, rights) in files.items():
                i = zipfile.ZipInfo(top + name)
                i.create_system, i.external_attr = system, (0o100000 | rights) << 16
                z.writestr(i, data)
        if listed:
            said = package.file_list(out)
            with zipfile.ZipFile(out, "a") as z:
                i = zipfile.ZipInfo(top + package.LIST)
                i.create_system, i.external_attr = system, 0o100644 << 16
                z.writestr(i, said)
        return out

    def test_older_launchers_take_it(self) -> None:
        """What app/scripts/core/self_update.gd of launchers out there counts on."""
        good = {"Zenith-Launcher.exe": (b"MZ..GDPC", 0o755), "README.txt": (b"a", 0o644)}
        self.assertEqual(package.problems(self.zip(good, platform="windows"), "windows"), [])
        for said, more in [("doesn't say what is in it", {"listed": False}), ("with the folder Launcher", {"top": "Launcher/"}), ("a file named", {"files": {**good, "a b.txt": (b"", 0o644)}})]:
            wrong = package.problems(self.zip(**{"files": good, "platform": "windows", **more}), "windows")
            self.assertEqual(len(wrong), 1, wrong)
            self.assertIn(said, wrong[0])
        script = (HERE.parent / "app/scripts/core/self_update.gd").read_text(encoding="utf-8")
        self.assertIn(f'const LIST := "{package.LIST}"', script)
        self.assertIn('const NAME := "^' + package.LISTED.pattern + '$"', script)
        for platform in package.SUPPORTED:
            self.assertIn(f'"{platform}": "{package.PLATFORMS[platform][1]}"', script)

    def test_linux(self) -> None:
        good = {"Zenith-Launcher.x86_64": (elf(), 0o755), "README.txt": (b"a\nb\n", 0o644)}
        self.assertEqual(package.problems(self.zip(good), "linux"), [])
        for change, said in [({"Zenith-Launcher.x86_64": (elf(), 0o644)}, "has the rights 644"), ({"README.txt": (b"a\r\n", 0o644)}, "Windows' line ends"),
                             ({"Player.exe": (b"MZ", 0o644)}, "is for Windows"), ({"Zenith-Launcher.x86_64": (elf(183), 0o755)}, "isn't a 64 bit program"),
                             ({"Zenith-Launcher.x86_64": (elf(end=b""), 0o755)}, "no launcher in it"), ({"Zenith-Launcher.x86_64": (elf(glibc=b"GLIBC_2.38"), 0o755)}, "needs glibc 2.38"),
                             ({"more/x.txt": (b"", 0o644)}, "aren't in one folder")]:
            wrong = package.problems(self.zip({**good, **change}), "linux")
            self.assertEqual(len(wrong), 1, wrong)
            self.assertIn(said, wrong[0])
        self.assertEqual(package.problems(self.zip({"README.txt": (b"", 0o644)}), "linux"), ["Zenith-Launcher.x86_64 isn't in it"])
        self.assertEqual(len(package.problems(self.zip(good, system=0), "linux")), 3, "a zip that says it is from DOS has no rights in it")

    def test_windows(self) -> None:
        self.assertEqual(package.problems(self.zip({"Zenith-Launcher.exe": (b"MZ..GDPC", 0o755)}, platform="windows"), "windows"), [])
        self.assertEqual(len(package.problems(self.zip({"Zenith-Launcher.exe": (elf(), 0o755)}, platform="windows"), "windows")), 1)

    def test_guide_names_the_oldest_linux(self) -> None:
        wanted = "glibc " + ".".join(map(str, package.GLIBC))
        for text in (package.START["linux"], (HERE.parent / "docs/USER-GUIDE.md").read_text(encoding="utf-8")):
            self.assertTrue(wanted in text, f"{wanted} isn't in the text that begins with {text[:40]!r}")


class Trial(Scratch):
    def test_picture(self) -> None:
        f = self.dir / "a.png"
        colours = trial.save_png(f, bytes([10, 20, 30, 0, 40, 50, 60, 0] * 6), 4, 3)
        data = f.read_bytes()
        at = data.index(b"IDAT")
        size = struct.unpack(">I", data[at - 4:at])[0]
        rows = zlib.decompress(data[at + 4:at + 4 + size])
        self.assertEqual((colours, data[:8], struct.unpack(">II", data[16:24])), (2, b"\x89PNG\r\n\x1a\n", (4, 3)))
        self.assertEqual(rows, (b"\0" + bytes([30, 20, 10, 60, 50, 40] * 2)) * 3, "red first")

    @unittest.skipUnless(trial.LINUX, "sizes of a 64 bit Linux")
    def test_x_structures(self) -> None:
        self.assertEqual([getattr(trial.Message, n).offset for n in ("window", "message_type", "format", "data")], [32, 40, 48, 56])
        self.assertEqual([getattr(trial.Attributes, n).offset for n in ("visual", "root", "map_state")], [24, 32, 92])
        self.assertEqual([getattr(trial.Picture, n).offset for n in ("data", "bytes_per_line", "bits_per_pixel")], [16, 44, 48])

    def test_installed_right(self) -> None:
        zip_file = self.dir / "Zenith.zip"
        with zipfile.ZipFile(zip_file, "w") as z:
            for name in ("Zenith-1/a.txt", "Zenith-1/server/run.sh"):
                i = zipfile.ZipInfo(name)
                i.create_system, i.external_attr = 3, 0o100755 << 16
                z.writestr(i, name)
        trial.unpack(zip_file, self.dir)
        self.assertEqual(trial.installed_right(zip_file, self.dir / "Zenith-1"), ([], []))
        self.write("Zenith-1/a.txt", "other")
        self.assertEqual(trial.installed_right(zip_file, self.dir / "Zenith-1")[0], ["Zenith-1/a.txt"])

    def test_mark(self) -> None:
        """One made-up section "dynamic" with DT_NEEDED, DT_FLAGS_1 (NOW) and its end."""
        head = b"\x7fELF" + b"\0" * 36 + struct.pack("<Q", 64) + b"\0" * 10 + struct.pack("<HH", 64, 2) + b"\0" * 2
        table = b"\0" * 64 + struct.pack("<IIQQQQIIQQ", 0, 6, 0, 0, 192, 48, 0, 0, 8, 16)
        f = self.write("lib.so", head + table + struct.pack("<QQQQQQ", 1, 5, 0x6FFFFFFB, 1, 0, 0))
        before = f.read_bytes()
        self.assertEqual((len(head), trial.stays_loaded(f), f.read_bytes() == before), (64, False, True), "looking changes nothing")
        self.assertTrue(trial.stays_loaded(f, mark=True) and trial.stays_loaded(f))
        self.assertEqual([(a, b) for a, b in zip(before, f.read_bytes()) if a != b], [(1, 9)])

    def test_serve(self) -> None:
        server = trial.serve({"/a.zip": self.write("a.zip", b"0123456789")})
        server.daemon_threads = False  # so that closing waits for them: Windows deletes no file that one still has open
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        port = server.server_address[1]
        ask = urllib.request.Request(f"http://127.0.0.1:{port}/a.zip", headers={"Range": "bytes=3-5"})
        with urllib.request.urlopen(ask, timeout=10) as r:
            self.assertEqual((r.status, r.read(), r.headers["Content-Range"]), (206, b"345", "bytes 3-5/10"))
        with urllib.request.urlopen(f"http://127.0.0.1:{port}/a.zip", timeout=10) as r:
            self.assertEqual((r.status, r.read()), (200, b"0123456789"))

    def test_zenith_assets(self) -> None:
        releases = [{"tag_name": "v" + v, "assets": [{"name": f"Zenith-{v}-{s}.zip"} for s in ("windows", "linux", "linux-arm64-unsupported")]} for v in ("0.3.3", "0.3.2", "0.2.2")]
        self.assertEqual([a["name"] for a in trial.zenith_assets(releases, ["0.2.2", "0.3.3"])], ["Zenith-0.2.2-linux.zip", "Zenith-0.3.3-linux.zip"])

    def test_private(self) -> None:
        zip_file = self.dir / "report.zip"
        with zipfile.ZipFile(zip_file, "w") as z:
            z.writestr("zenith/godot.log", "at /home/<user>/x on WERKSTATT")
        self.assertEqual(trial.private(zip_file, ["werkstatt", "jo", "/home/anna", ""]), ["werkstatt"])

    def test_one_step_that_breaks_stops_no_other(self) -> None:
        report = trial.Report(self.dir)

        def breaks(_report: object, number: int) -> int:
            return 1 // number

        with contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual((trial.guarded(report, "a", breaks, 1), trial.guarded(report, "b", breaks, 0)), (1, None))
        self.assertEqual([(r[0], r[2]) for r in report.rows], [("b", False)])

    @unittest.skipUnless(trial.LINUX, "Xvfb is only there")
    def test_screen_lives(self) -> None:
        """One that takes its time between its number and the line's end, as Xvfb sometimes does."""
        stand_in = self.write("bin/Xvfb", f"#!{sys.executable}\nimport os, sys, time\nfd = int(sys.argv[2])\nos.write(fd, b'7')\ntime.sleep(0.5)\nos.write(fd, b'\\n')\ntime.sleep(60)\n")
        stand_in.chmod(0o755)
        with mock.patch.dict(os.environ, {"PATH": f"{stand_in.parent}:{os.environ['PATH']}"}), contextlib.redirect_stdout(io.StringIO()):
            env = {}
            x = trial.screen(trial.Report(self.dir), False, env, self.dir)
        self.addCleanup(x.wait)
        self.addCleanup(x.kill)
        self.assertEqual(env["DISPLAY"], ":7")
        with self.assertRaises(subprocess.TimeoutExpired):
            x.wait(1.5)

    def test_kit_has_what_there_is(self) -> None:
        self.assertEqual([p for p in trial.KIT if not (trial.ROOT / p).exists()], [])

    def test_report(self) -> None:
        report = trial.Report(self.dir)
        report.facts = {"system": "Ubuntu"}
        with contextlib.redirect_stdout(io.StringIO()):
            report.say("a", "one", True)
            report.say("a", "two", None, "no screen")
            self.assertEqual(report.write(), 0)
            report.say("b", "three", False, "why | so")
            self.assertEqual(report.write(), 1)
        text = (self.dir / "report.md").read_text(encoding="utf-8")
        self.assertIn("1 passed, 1 failed, 1 not run", text)
        self.assertIn("| b | three | FAILED | why / so |", text)
        self.assertIn("- system: Ubuntu", text)


if __name__ == "__main__":
    unittest.main()
