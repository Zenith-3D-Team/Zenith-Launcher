"""What runs that were stopped half way left in the temp folder: check.py takes it away at its end, or by hand:

  python launcher/tools/leftovers.py [--hours 6] [--also zenith-guide-shots-] [--look]

Only folders with a name of the launcher's tools, directly in the temp folder, that nobody wrote in for that long and no program
has open. A link in one goes as a link; what it leads to stays (tools/safe_delete.py).
"""

from __future__ import annotations

import argparse
import os
import pathlib
import sys
import tempfile
import time

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[2] / "tools"))
import safe_delete  # noqa: E402

# As the tools of launcher/ name their folders (tempfile.mkdtemp and TemporaryDirectory).
OURS = ("zenith-launcher-check-", "zenith-launcher-look-", "zenith-launcher-build-", "zenith-addon-settings-", "zenith-tools-test-", "zl-")
HOURS = 6.0  # the logs of a run that failed are there that long; no run takes an hour
GOING = ".going"


def last_written(folder: pathlib.Path) -> float:
    """When something was last made in it, two folders deep: every check has a folder of its own there."""
    newest = folder.lstat().st_mtime
    for a in os.scandir(folder):
        newest = max(newest, a.stat(follow_symlinks=False).st_mtime)
        if a.is_dir(follow_symlinks=False) and not safe_delete.is_link(a.path):
            newest = max([newest, *(b.stat(follow_symlinks=False).st_mtime for b in os.scandir(a.path))])
    return newest


def old_ones(temp: pathlib.Path, hours: float = HOURS, also: tuple[str, ...] = ()) -> list[pathlib.Path]:
    out = []
    for entry in os.scandir(temp):
        if entry.name.startswith(OURS + also) and entry.is_dir(follow_symlinks=False) and not safe_delete.is_link(entry.path):
            try:
                if last_written(pathlib.Path(entry.path)) < time.time() - hours * 3600:
                    out.append(pathlib.Path(entry.path))
            except OSError:
                pass  # another run takes it away at this moment, or it may not be read
    return sorted(out)


def take_away(folder: pathlib.Path) -> bool:
    """False when it is still there, as a program has something in it open: Windows then doesn't let it be renamed."""
    name = folder.name.removesuffix(GOING) if folder.name.endswith(GOING) else folder.name + GOING
    try:
        going = folder.rename(folder.with_name(name))
    except OSError:
        return False
    try:
        safe_delete.remove_tree(going)
    except OSError:
        return False
    return not going.exists()


def tidy(temp: pathlib.Path | None = None, hours: float = HOURS, also: tuple[str, ...] = ()) -> int:
    return sum(take_away(f) for f in old_ones(temp or pathlib.Path(tempfile.gettempdir()), hours, also))


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--hours", type=float, default=HOURS)
    ap.add_argument("--also", action="append", default=[], help="another beginning of a name")
    ap.add_argument("--look", action="store_true", help="only say which ones")
    args = ap.parse_args()
    if args.hours < 1 or any(len(a) < 6 for a in args.also):
        ap.error("at least an hour, and at least six letters of a name")
    temp = pathlib.Path(tempfile.gettempdir())
    old = old_ones(temp, args.hours, tuple(args.also))
    if args.look:
        print("\n".join(map(str, old)))
        print(f"{len(old)} folders")
        return 0
    gone = [f for f in old if take_away(f)]
    print(f"{len(gone)} of {len(old)} folders taken away" + "".join(f"\nstill there: {f}" for f in old if f not in gone))
    return 0


if __name__ == "__main__":
    sys.exit(main())
