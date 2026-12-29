"""window_case.py without a window: its exit codes, the stop when somebody touches the PC, the time limit, and that it ends
what it started. No game; check.py runs it.

  python launcher/tools/test_window_case.py
"""

from __future__ import annotations

import argparse
import contextlib
import io
import json
import os
import pathlib
import subprocess
import sys
import tempfile
import time
import unittest
from unittest import mock

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))

import window_case as wc  # noqa: E402

SLEEPER = [sys.executable, "-c", "import time; time.sleep(60)"]
QUIET = getattr(subprocess, "CREATE_NO_WINDOW", 0)


def gone(program: subprocess.Popen) -> bool:
    try:
        program.wait(10)
    except subprocess.TimeoutExpired:
        program.kill()
        return False
    return True


@unittest.skipUnless(os.name == "nt", "the case is for Windows")
class Window(unittest.TestCase):
    def setUp(self) -> None:
        folder = tempfile.TemporaryDirectory(prefix="wc-test-")
        self.addCleanup(folder.cleanup)
        self.dir = pathlib.Path(folder.name).resolve()
        self.out = self.dir / "out"
        self.out.mkdir()
        temp = mock.patch.object(tempfile, "tempdir", str(self.dir))
        temp.start()
        self.addCleanup(temp.stop)

    def case(self, run) -> wc.Case:
        """A case whose steps are `run`(case, watch)."""
        case = wc.Case(argparse.Namespace(out=self.out, zenith=self.dir), None, self.dir, "godot")
        case.run = lambda watch, _job: run(case, watch)
        return case

    def play(self, run, seconds=30.0, **watching) -> tuple[wc.Stop, dict]:
        said = io.StringIO()
        real = subprocess.Popen
        with contextlib.redirect_stdout(said):
            end = wc.play(self.case(run), wc.Job(), seconds, **{"touch": lambda: 1, "step": 0.05, **watching})
        self.assertIs(subprocess.Popen, real)
        return end, json.loads((self.out / "result.json").read_text(encoding="utf-8"))

    @staticmethod
    def all_right(case, _watch, but=()) -> None:
        for name in wc.POINTS:
            if name not in but:
                case.point(name, True)

    def test_only_all_points_are_a_pass(self) -> None:
        end, result = self.play(self.all_right)
        self.assertEqual((end.code, result["exit_code"], end.why.startswith("passed")), (0, 0, True))
        self.assertIn("switched on by the test", result["in_place"])
        for name in wc.POINTS:
            end, result = self.play(lambda c, w, n=name: self.all_right(c, w, (n,)))
            self.assertEqual((end.code, result["points"][name]["checked"]), (1, False), name)
            self.assertIn("never looked at", end.why)

    def test_a_point_once_wrong_stays_wrong(self) -> None:
        def run(case, watch):
            case.point("kept", False, "it was written to")
            self.all_right(case, watch)
        end, result = self.play(run)
        self.assertEqual((end.code, result["points"]["kept"]["ok"]), (1, False))
        self.assertIn("it was written to", end.why)

    def test_nothing_checked_is_no_pass(self) -> None:
        self.assertEqual(self.play(lambda _c, _w: None)[0].code, 1)

    def test_a_fault_of_the_test_is_invalid(self) -> None:
        end, result = self.play(lambda _c, _w: 1 / 0)
        self.assertEqual((end.code, result["exit_code"]), (2, 2))

    def test_somebody_touches_the_pc(self) -> None:
        """It stops at once, with all that was started, and says why, whatever failed because of it."""
        started, touched = [], [1]

        def run(_case, _watch):
            started.append(subprocess.Popen(SLEEPER, creationflags=QUIET))
            touched[0] = 2
            started[0].wait()
            raise RuntimeError("the program is gone")

        at = time.monotonic()
        end, result = self.play(run, touch=lambda: touched[0])
        self.assertTrue(gone(started[0]))
        self.assertEqual((end.code, end.why, result["exit_code"]), (75, wc.TOUCHED, 75))
        self.assertLess(time.monotonic() - at, 10)

    def test_the_time_is_up(self) -> None:
        started = []

        def run(_case, watch):
            started.append(subprocess.Popen(SLEEPER, creationflags=QUIET))
            while True:
                watch.check()
                time.sleep(0.02)

        end, _ = self.play(run, seconds=0.5)
        self.assertTrue(gone(started[0]))
        self.assertEqual(end.code, 1)
        self.assertIn("wasn't done after", end.why)

    def test_a_main_thread_that_hangs(self) -> None:
        """Then the watch writes the result and ends the process itself."""
        left = []
        end, result = self.play(lambda _c, _w: time.sleep(1.5), seconds=0.1, grace=0.3, leave=lambda code: left.append((code, (self.out / "result.json").is_file())))
        self.assertEqual((left, end.code, result["exit_code"]), ([(1, True)], 1, 1))

    def test_what_was_started_ends_with_it(self) -> None:
        """Also what a started program started itself, and only that."""
        mine = subprocess.Popen(SLEEPER, creationflags=QUIET)
        self.addCleanup(mine.kill)
        note = self.dir / "pid"
        code = f"import subprocess,sys,time; p=subprocess.Popen([sys.executable,'-c','import time; time.sleep(60)']); open({str(note)!r},'w').write(str(p.pid)); time.sleep(60)"
        seen = []

        def run(case, watch):
            subprocess.Popen([sys.executable, "-c", code], creationflags=QUIET)
            while not note.is_file() or not note.read_text():
                time.sleep(0.05)
            seen.append(wc.Process(int(note.read_text())))
            self.all_right(case, watch)

        self.assertEqual(self.play(run)[0].code, 0)
        end = time.monotonic() + 10
        while not seen[0].ended() and time.monotonic() < end:
            time.sleep(0.05)
        self.assertTrue(seen[0].ended())
        self.assertIsNone(mine.poll())

    def test_the_whole_process_killed(self) -> None:
        """The job goes with the process that made it, so nothing stays behind it either."""
        code = ("import sys,subprocess,time; sys.path.insert(0, %r); import window_case as wc; j=wc.Job(); p=subprocess.Popen([sys.executable,'-c','import time; time.sleep(60)']); "
                "j.add(p); print(p.pid, flush=True); time.sleep(60)" % str(wc.HERE))
        runner = subprocess.Popen([sys.executable, "-c", code], stdout=subprocess.PIPE, text=True, creationflags=QUIET)
        child = wc.Process(int(runner.stdout.readline()))
        self.assertFalse(child.ended())
        runner.kill()
        runner.wait()
        runner.stdout.close()
        time.sleep(1)
        self.assertTrue(child.ended())

    # before it starts

    def main(self, *more: str, idle=1000.0, running=(), zenith=True) -> tuple[int, str, dict]:
        root = self.dir / "checkout"
        for file in ("launcher/app/project.godot", "launcher/app/tests/window_case.tscn", "zenith/Zenith.exe" if zenith else "zenith/none", "tools/saves_in_place_check.py"):
            (root / file).parent.mkdir(parents=True, exist_ok=True)
            (root / file).write_text("", encoding="ascii")
        tools = mock.Mock()
        tools.scratch_server.find_factorio.return_value = root / "factorio.exe"
        said = io.StringIO()
        said.reconfigure = lambda **_how: None
        line = ["window_case.py", "--zenith", str(root / "zenith"), "--launcher", str(root / "launcher"), "--checks", str(root / "tools"), "--out", str(self.out), *more]
        with mock.patch.object(sys, "argv", line), mock.patch.object(wc, "load", return_value=tools), mock.patch.object(wc, "idle_seconds", return_value=idle), \
                mock.patch.object(wc.trial, "processes", return_value=list(running)), mock.patch.object(wc.trial, "window_of", side_effect=lambda pid: pid), mock.patch.object(wc.trial.check, "main_checkout", return_value=root), \
                mock.patch.object(wc.trial.check, "godot_path", return_value="godot"), mock.patch.object(wc.importlib.util, "find_spec", return_value=object()), \
                mock.patch.object(wc, "play", return_value=wc.Stop(0, "passed: for this test")), contextlib.redirect_stdout(said):
            code = wc.main()
        return code, said.getvalue().strip().splitlines()[-1], json.loads((self.out / "result.json").read_text(encoding="utf-8"))

    def test_what_is_missing_is_not_run(self) -> None:
        self.assertEqual(self.main()[:2], (0, "passed: for this test"))
        self.assertFalse((self.dir / "checkout/art-src/alt/runs/window.lock").exists())
        (self.dir / "checkout/zenith/Zenith.exe").unlink()
        got = [self.main(zenith=False), self.main("--checks", str(self.dir)), self.main("--launcher", str(self.dir)), self.main(idle=30.0),
               self.main(running=[{"name": "Zenith.exe", "pid": 7}])]
        self.assertEqual(self.main(running=[{"name": "factorio.exe", "pid": 0}])[0], 0, "a server without a window is in nobody's way")
        self.assertEqual([g[0] for g in got], [75] * 5)
        self.assertEqual([g[2]["exit_code"] for g in got], [75] * 5)
        self.assertEqual(got[3][1], wc.TOUCHED)
        self.assertIn("Zenith.exe (7)", got[4][1])

    def test_locks(self) -> None:
        lock = self.dir / "checkout/art-src/alt/runs/window.lock"
        lock.parent.mkdir(parents=True)
        lock.write_text(f"belts pid {os.getpid()}\n", encoding="ascii")
        code, said, _ = self.main()
        self.assertEqual((code, "another test has the screen" in said, lock.exists()), (75, True, True))
        self.assertEqual(self.main("--lock-of", str(os.getpid()))[0], 0)
        self.assertTrue(lock.exists())
        self.assertIn(os.getppid(), wc.callers())
        lock.write_text(f"night-gate pid {os.getppid()}\n", encoding="ascii")
        self.assertEqual((self.main()[0], lock.exists()), (0, True), "the lock of whoever started it is its own")
        lock.unlink()
        tests = self.dir / "checkout/art-src/check-logs/TEST-LOCK.json"
        tests.parent.mkdir(parents=True)
        tests.write_text('{"on": true}', encoding="ascii")
        self.assertEqual(self.main()[0], 75)

    def test_the_drivers_files(self) -> None:
        watch = wc.Watch(mock.Mock(), 60, None, touch=lambda: 1)
        alive = [True]
        d = wc.Driver("Zenith", self.dir / "drive", watch, lambda: alive[0])
        (d.dir / "1.done").write_text('{"top": "Overwrite"}', encoding="utf-8")
        self.assertEqual(d.do("state"), {"top": "Overwrite"})
        self.assertEqual(json.loads((d.dir / "1.do").read_text()), ["state"])
        with self.assertRaises(wc.Stop) as slow:
            d.do("click", "SaveGame", seconds=0.1)
        alive[0] = False
        with self.assertRaises(wc.Stop) as ended:
            d.do("state")
        self.assertIn("gave no answer", slow.exception.why)
        self.assertIn("ended by itself", ended.exception.why)


if __name__ == "__main__":
    unittest.main()
