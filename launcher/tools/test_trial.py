"""What trial.py does before and after its trial: the window lock, Pillow, the folders. No window, no game; check.py runs it.

  python launcher/tools/test_trial.py
"""

from __future__ import annotations

import contextlib
import io
import os
import pathlib
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))

import trial  # noqa: E402


class Trial(unittest.TestCase):
    def setUp(self) -> None:
        folder = tempfile.TemporaryDirectory(prefix="zl-test-")
        self.addCleanup(folder.cleanup)
        self.root = pathlib.Path(folder.name)
        self.lock = self.root / "art-src/alt/runs/window.lock"
        self.lock.parent.mkdir(parents=True)
        (self.root / "Zenith-0.3.3.zip").write_bytes(b"zip")
        for name, value in (("main_checkout", self.root), ("godot_path", "godot")):
            p = mock.patch.object(trial.check, name, return_value=value)
            p.start()
            self.addCleanup(p.stop)
        p = mock.patch.object(trial.importlib.util, "find_spec", return_value=object())  # Pillow is there, for the test
        p.start()
        self.addCleanup(p.stop)

    def start(self, *more: str, running: list | None = None) -> tuple[object, str]:
        """main()'s answer or what it ended with, and what it said."""
        said = io.StringIO()
        line = ["trial.py", "--zip", str(self.root / "Zenith-0.3.3.zip"), "--out", str(self.root / "out"), *more]
        with mock.patch.object(sys, "argv", line), mock.patch.object(trial, "processes", return_value=running or []), \
                mock.patch.object(tempfile, "mkdtemp", side_effect=self.folder), contextlib.redirect_stdout(said):
            try:
                return trial.main(), said.getvalue()
            except (SystemExit, KeyboardInterrupt, OSError) as e:
                return e, said.getvalue()

    def folder(self, **_named) -> str:
        made = self.root / "work"
        made.mkdir(exist_ok=True)
        return str(made)

    def test_the_lock_goes_on_every_way_out(self) -> None:
        for end in (SystemExit("the export failed"), KeyboardInterrupt(), OSError("no room")):
            held = []

            def export(*_a, _end=end, _held=held):
                _held.append(self.lock.read_text())
                raise _end

            with mock.patch.object(trial, "packaged", side_effect=export):
                got, _ = self.start("--packaged")
            self.assertIs(type(got), type(end))
            self.assertIn(f"pid {os.getpid()}", held[0])
            self.assertFalse(self.lock.exists(), end)
            for f in (self.root / "work").iterdir():
                f.rmdir()
        self.assertEqual(self.start("--dry-run")[0], 0)
        self.assertFalse(self.lock.exists())

    def test_stopped_by_hand(self) -> None:
        """Ctrl+C while the launcher runs: it is ended, and what it started, before anybody else gets the screen."""
        real, order = subprocess.Popen, []

        class Launcher:
            """Its program is a Python that waits; whoever reads what it says is interrupted."""

            def __init__(self, _line, **_how) -> None:
                self.program = real([sys.executable, "-c", "import time; time.sleep(60)"], creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
                self.poll, self.wait = self.program.poll, self.program.wait

            @property
            def stdout(self):
                raise KeyboardInterrupt

            def kill(self) -> None:
                order.append("the launcher")
                self.program.kill()

        mine = [{"pid": 1, "name": "Zenith.exe", "path": str(self.root / "work/z/Zenith.exe"), "line": ""}]
        ended = lambda some: order.extend([p["name"] for p in some] + [self.lock.exists()])  # noqa: E731
        with mock.patch.object(trial.subprocess, "Popen", Launcher), mock.patch.object(trial, "end_all", side_effect=ended), \
                mock.patch.object(trial, "leftovers", return_value=mine), mock.patch.object(trial, "players_files", return_value={}), \
                mock.patch.object(trial.subprocess, "CREATE_NO_WINDOW", getattr(subprocess, "CREATE_NO_WINDOW", 0), create=True):  # (Linux has none, and trial.py is for Windows)
            got, _ = self.start()
        self.assertIsInstance(got, KeyboardInterrupt)
        self.assertEqual(order, ["the launcher", "Zenith.exe", True])
        self.assertFalse(self.lock.exists())

    def test_another_ones_lock(self) -> None:
        self.lock.write_text(f"belts pid {os.getpid()}\n")
        got, said = self.start("--dry-run")
        self.assertEqual((got, "BLOCKED" in said, "belts pid" in said), (1, True, True))
        got, _ = self.start("--dry-run", "--lock-of", str(os.getpid()))
        self.assertEqual((got, self.lock.read_text()), (0, f"belts pid {os.getpid()}\n"))
        over = subprocess.Popen([sys.executable, "-c", ""], creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
        over.wait()
        self.lock.write_text(f"launcher trial pid {over.pid}\n")
        self.assertEqual(self.start("--dry-run")[0], 0, "the lock of a program that is gone is nobody's")

    def test_pillow_is_looked_for_first(self) -> None:
        with mock.patch.object(trial.importlib.util, "find_spec", return_value=None):
            got, said = self.start("--dry-run")
            self.assertEqual((got, "Pillow" in said, self.lock.exists()), (1, True, False))
            self.assertEqual(self.start("--dry-run", "--no-game")[0], 0)

    def test_new_folders_but_the_same_packages(self) -> None:
        env = trial.own_folders(self.root)
        for name in ("APPDATA", "LOCALAPPDATA", "ProgramData"):
            self.assertTrue(env[name].startswith(str(self.root)))
        self.assertEqual(len([k for k in env if k.upper() == "PROGRAMDATA"]), 1)
        ask = [sys.executable, "-c", "import site; print(site.getusersitepackages())"]
        theirs, ours = (subprocess.run(ask, env=e, capture_output=True, text=True, creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0)).stdout
                        for e in (env, dict(os.environ)))
        self.assertEqual(theirs, ours)


if __name__ == "__main__":
    unittest.main()
