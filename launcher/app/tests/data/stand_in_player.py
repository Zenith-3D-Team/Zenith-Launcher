"""Stands in for the launcher's video player (launcher/player/) in tests: the same words in, the same words out, no
window. Writes what it was told to the file given first, one line each; the second argument says how it behaves."""
import sys

log, mode = open(sys.argv[1], "a", encoding="utf-8"), sys.argv[2]
again = "args " in open(sys.argv[1], encoding="utf-8").read()  # not the first one of this test


def note(line):
    log.write(line + "\n")
    log.flush()


def say(line):
    sys.stdout.write(line + "\n")
    sys.stdout.flush()


note("args " + " ".join(sys.argv[3:]))
if mode == "gone":
    sys.exit(3)
if mode.startswith("failed"):
    say(mode)
elif mode == "noise":
    say("x" * 9000)
elif mode != "silent":
    say("ready")
    say("nonsense")
    say("playing")
if mode == "crashes always" or (mode == "crashes once" and not again):
    say("failed crashed 0 -1073741819")
if mode.startswith("sound"):
    say(mode)
if mode == "full":
    say("full on")
for line in sys.stdin:
    note(line.strip())
    if line.strip() == "stop":
        break
note("over")
