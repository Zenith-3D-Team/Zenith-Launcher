"""Writes launcher/app/data/videos.json, the playlist's videos the launcher comes with, from YouTube's public feed.

  python launcher/tools/videos.py            asks YouTube
  python launcher/tools/videos.py feed.xml   from a feed saved before

While the feed is out, YouTube's oEmbed still names the playlist's newest video: that one is added to the list there is.
Before each release of the launcher (docs/RELEASING.md). A player whose launcher may ask YouTube gets newer ones by itself.
"""

from __future__ import annotations

import datetime
import json
import pathlib
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET

APP = pathlib.Path(__file__).resolve().parents[1] / "app"
NS = {"a": "http://www.w3.org/2005/Atom", "yt": "http://www.youtube.com/xml/schemas/2015", "media": "http://search.yahoo.com/mrss/"}


OEMBED = "https://www.youtube.com/oembed?format=json&url="


def ask(url: str) -> bytes:
    with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "Zenith-Launcher-tools"}), timeout=30) as r:
        return r.read(2 << 20)


def write(playlist: str, videos: list[dict]) -> int:
    videos.sort(key=lambda v: -v["published"])
    data = {"playlist": playlist, "asked": int(time.time()), "videos": videos}
    (APP / "data/videos.json").write_text(json.dumps(data, indent=1, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    print(f"{len(videos)} videos, the newest: {videos[0]['title']}")
    return 0


def newest_only(playlist: str, why: str) -> int:
    print(f"the feed can't be read ({why}); asking oEmbed for the newest video")
    videos = json.loads((APP / "data/videos.json").read_text(encoding="utf-8"))["videos"]
    try:
        picture = json.loads(ask(OEMBED + urllib.parse.quote(f"https://www.youtube.com/playlist?list={playlist}", safe="")))["thumbnail_url"]
        found = re.match(r"https://i\.ytimg\.com/vi/([\w-]{11})/", picture, re.A)
        if not found:
            sys.exit("the playlist's picture isn't a video's: nothing was changed")
        if all(v["id"] != found[1] for v in videos):
            title = json.loads(ask(OEMBED + urllib.parse.quote(f"https://www.youtube.com/watch?v={found[1]}", safe="")))["title"]
            videos.append({"id": found[1], "title": title, "published": int(time.time()), "about": ""})
            print("its day is today's and it has no words: write the real ones into data/videos.json")
    except (OSError, ValueError, KeyError) as err:
        sys.exit(f"oEmbed can't be read either ({err}): nothing was changed")
    return write(playlist, videos)


def main() -> int:
    source = (APP / "scripts/core/videos.gd").read_text(encoding="utf-8")
    playlist = re.search(r'^const PLAYLIST := "([\w-]+)"', source, re.M).group(1)
    try:
        xml = pathlib.Path(sys.argv[1]).read_bytes() if len(sys.argv) > 1 else ask(f"https://www.youtube.com/feeds/videos.xml?playlist_id={playlist}")
    except urllib.error.URLError as err:
        return newest_only(playlist, str(err))
    if b"<!DOCTYPE" in xml or b"<!ENTITY" in xml:
        sys.exit("that isn't a feed: nothing was changed")
    videos = []
    for e in ET.fromstring(xml).findall("a:entry", NS):
        when = datetime.datetime.fromisoformat(e.findtext("a:published", "", NS))
        videos.append({"id": e.findtext("yt:videoId", "", NS), "title": e.findtext("a:title", "", NS), "published": int(when.timestamp()),
                       "about": (e.findtext("media:group/media:description", "", NS) or "").strip()})
    if not videos:
        sys.exit("no videos in it: nothing was changed")
    return write(playlist, videos)


if __name__ == "__main__":
    sys.exit(main())
