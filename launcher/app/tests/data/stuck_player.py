"""Stands in for a video player (launcher/player/) that hangs: it says that it plays, then hears nothing any more, neither
"stop" nor the end of its input. It ends by itself after a while, so that a red test leaves nothing behind."""
import sys
import time

sys.stdout.write("ready\nplaying\n")
sys.stdout.flush()
time.sleep(float(sys.argv[1]))
