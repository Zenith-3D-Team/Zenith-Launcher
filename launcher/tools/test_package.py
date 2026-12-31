"""The Windows package isn't built without its video player by mistake, and its README names what is really there. Nothing is
exported; check.py runs it.

  python launcher/tools/test_package.py
"""

from __future__ import annotations

import contextlib
import io
import pathlib
import re
import sys
import tempfile
import unittest
import zipfile
from unittest import mock

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))

import package_launcher as p  # noqa: E402


class Package(unittest.TestCase):
    def setUp(self) -> None:
        folder = tempfile.TemporaryDirectory(prefix="zl-test-")
        self.addCleanup(folder.cleanup)
        self.root = pathlib.Path(folder.name)
        self.player = self.root / "launcher/player/bin/Zenith-Launcher-Player.exe"

    def build(self, *more: str) -> tuple[object, str, list]:
        """main()'s answer or what it ended with, what it said, and [platform, with the player] of each package."""
        said, built = io.StringIO(), []

        def package(_godot, platform, _work, with_player=True):
            built.append([platform, with_player])
            out = self.root / f"{platform}.zip"
            out.write_bytes(b"zip")
            return out

        def plain(out):
            self.plains.append(out.name)
            return out

        self.plains = []
        with mock.patch.multiple(p, PLAYER=self.player, LAUNCHER=self.root / "launcher", ROOT=self.root, package=package, plain=plain, scan_sources=lambda _w: True), \
                mock.patch.object(p.check, "guide_check", return_value=(0, "")), \
                mock.patch.object(sys, "argv", ["package_launcher.py", "--godot", "godot", *more]), contextlib.redirect_stdout(said):
            try:
                return p.main(), said.getvalue(), built
            except SystemExit as e:
                return str(e), said.getvalue(), built

    def test_without_the_player_it_stops(self) -> None:
        for more in ([], ["--platform", "supported"], ["--platform", "all"]):
            end, _said, built = self.build(*more)
            self.assertIn("launcher/player/bin/Zenith-Launcher-Player.exe is missing", str(end))
            self.assertIn("--without-player", str(end))
            self.assertEqual(built, [])

    def test_unless_told_and_then_it_says_so_last(self) -> None:
        end, said, built = self.build("--platform", "supported", "--without-player")
        self.assertEqual((end, built), (0, [["windows", False], ["linux", False]]))
        self.assertIn("WITHOUT the video player", said.strip().splitlines()[-1])
        self.assertEqual(self.plains, ["windows.zip", "linux.zip"])  # each gets its zip without a number too

    def test_with_it_there_is_nothing_to_say(self) -> None:
        self.player.parent.mkdir(parents=True)
        self.player.write_bytes(b"player")
        end, said, built = self.build()
        self.assertEqual((end, built), (0, [["windows", True]]))
        self.assertNotIn("WITHOUT", said)

    def test_linux_needs_none(self) -> None:
        self.assertEqual(self.build("--platform", "linux")[0], 0)


class TrialBuild(unittest.TestCase):
    """The launcher players get reads nothing from a file beside it; the builds that do can't be taken for it."""

    def setUp(self) -> None:
        folder = tempfile.TemporaryDirectory(prefix="zl-test-")
        self.addCleanup(folder.cleanup)
        self.root = pathlib.Path(folder.name)
        self.app = self.root / "app"
        self.app.mkdir()
        (self.app / "project.godot").write_bytes((p.APP / "project.godot").read_bytes())

    def package(self, app: pathlib.Path | None, to: pathlib.Path) -> tuple[pathlib.Path, str]:
        def export(_godot, _platform, folder, _app):
            folder.mkdir(parents=True)
            (folder / "Zenith-Launcher.exe").write_bytes(b"MZ..GDPC")
            return folder / "Zenith-Launcher.exe"

        with mock.patch.multiple(p, export=export, scan=lambda _z: True, APP=self.app, OUT=self.root / "out"):
            out = p.package("godot", "windows", self.root / f"work-{to.name}", False, app, to)
        with zipfile.ZipFile(out) as z:
            return out, z.read(f"Zenith-Launcher-{p.version()}/README.txt").decode()

    def test_the_public_one_is_closed(self) -> None:
        out, readme = self.package(None, self.root / "out")
        self.assertEqual(out.name, f"Zenith-Launcher-{p.version()}-windows.zip")
        self.assertNotIn("TRIAL", readme)
        for change in (("=true", "=false"), (p.CLOSED + "\n", ""), (p.CLOSED + "\n", p.TRIAL + "\n")):
            text = (p.APP / "project.godot").read_text(encoding="utf-8")
            (self.app / "project.godot").write_text(text.replace(p.CLOSED, p.CLOSED.replace(*change)) if change[0] == "=true" else text.replace(*change), encoding="utf-8")
            with self.assertRaises(SystemExit):
                self.package(None, self.root / f"again{change[1][:9].strip()}")

    def test_a_trial_one_says_what_it_is(self) -> None:
        with mock.patch.object(p, "APP", self.app):
            app = p.trial_app(self.root / "trial-app", "9.8.7")
        text = (app / "project.godot").read_text(encoding="utf-8")
        self.assertIn(p.TRIAL, text)
        self.assertNotIn(p.CLOSED, text)
        self.assertIn('config/version="9.8.7"', text)
        with mock.patch.object(p, "version", return_value="9.8.7"):
            out, readme = self.package(app, self.root / "trials")
        self.assertEqual(out.name, "Zenith-Launcher-9.8.7-windows-trial.zip")
        self.assertIn("Zenith Launcher 9.8.7 (TRIAL BUILD", readme)
        self.assertIn('" (trial build)" if ProjectSettings.get_setting("application/%s"' % p.TRIAL.split("=")[0], (p.APP / "scripts/main.gd").read_text(encoding="utf-8"))

    def test_never_where_the_public_ones_are(self) -> None:
        for to in (p.OUT, p.OUT / "more", p.OUT.parent / "app/../out"):
            with self.assertRaises(SystemExit) as e, mock.patch.object(p, "export", side_effect=AssertionError("it was built")):
                p.trial("godot", "windows", self.root, to)
            self.assertIn("name another folder", str(e.exception))


class Readme(unittest.TestCase):
    WINDOWS = {"More info", "Run anyway"}  # buttons of Windows' own warning

    def test_every_button_it_names_is_in_the_launcher(self) -> None:
        pages = "\n".join(f.read_text(encoding="utf-8") for f in (p.APP / "scripts").rglob("*.gd"))
        buttons = "\n".join(line for line in pages.splitlines() if re.search(r"button\(", line))
        texts = [p.README, *p.START.values()]
        named = {n for t in texts for n in re.findall(r'"([^"]+)"', t)} - self.WINDOWS
        self.assertIn("Install", named)
        self.assertEqual([n for n in sorted(named) if f'"{n}"' not in buttons], [])
        titles = re.search(r"const PAGES.*?\n\]", pages, re.S).group(0)
        for page in {n for t in texts for n in re.findall(r"\b([A-Z]\w+) page", t)}:
            self.assertIn(f'"{page}"', titles)


if __name__ == "__main__":
    unittest.main()
