"""The pictures of the Model packs page's Mods list: launcher/app/assets/mods/<add-on id>.webp, and <add-on id>-card.webp for its card;
and placeholder-bar.webp, the PLACEHOLDER bar the launcher puts above a card's picture.

  python launcher/tools/mod_pictures.py --clones <the clone of Zenith-Mod-Models>/packs

Each is the add-on's own preview (pack.json `preview`), made by Zenith's model tools and GPL-3.0 as the add-on is, smaller.
Its preview has the bar on it already, put there by the repository's banner.py; one without it is refused here.
Run it again when an add-on's preview changed. Needs Pillow.
"""

import argparse
import importlib
import json
import pathlib
import sys

from PIL import Image

LAUNCHER = pathlib.Path(__file__).resolve().parents[1]
ENTRIES = LAUNCHER / "hub" / "entries" / "addons"
OUT = LAUNCHER / "app" / "assets" / "mods"
WIDEST = 800
CARD = (690, 300)
BAR = (1400, 88)  # twice as high as on a card, and wider than any card
## What of a preview its card shows, in the preview's own pixels: one part, or several beside each other. A preview that
## isn't here is shown whole.
PARTS = {
    "aircraft-models": [(0, 215, 760, 545)],
    "cargo-ships-models": [(4, 182, 978, 408)],
    "flare-stack-models": [(0, 190, 960, 607)],
    "fluid-must-flow-models": [(4, 90, 312, 360), (4, 406, 312, 676), (4, 722, 300, 982)],
    "helicopter-models": [(0, 190, 1920, 1025)],
    "krastorio-2-models": [(60, 300, 1860, 970)],
    "ks-power-models": [(60, 185, 1500, 811)],
    "mining-drones-models": [(230, 190, 1710, 833)],
}


def card(image: Image.Image, parts: list[tuple[int, int, int, int]]) -> Image.Image:
    """The parts beside each other, whole, on the colour of the first one's corner."""
    pieces = [image.crop(p) for p in parts] or [image]
    high = min(p.height for p in pieces)
    pieces = [p.resize((round(p.width * high / p.height), high), Image.LANCZOS) for p in pieces]
    row = Image.new("RGB", (sum(p.width for p in pieces), high))
    x = 0
    for p in pieces:
        row.paste(p, (x, 0))
        x += p.width
    scale = min(CARD[0] / row.width, CARD[1] / row.height)
    row = row.resize((round(row.width * scale), round(row.height * scale)), Image.LANCZOS)
    out = Image.new("RGB", CARD, row.getpixel((6, 6)))
    out.paste(row, ((CARD[0] - row.width) // 2, (CARD[1] - row.height) // 2))
    return out


def main() -> int:
    ap = argparse.ArgumentParser(description="The pictures of the models for mods.")
    ap.add_argument("--clones", type=pathlib.Path, required=True)
    args = ap.parse_args()
    folders = {}
    for manifest in args.clones.glob("*/addon.json"):
        said = json.loads(manifest.read_text(encoding="utf-8-sig"))
        if said.get("model_pack"):
            folders[said["id"]] = manifest.parent / said["model_pack"]
    sys.dont_write_bytecode = True
    sys.path.insert(0, str(args.clones.resolve().parent))
    banner = importlib.import_module("banner")
    OUT.mkdir(parents=True, exist_ok=True)
    banner.bar(*BAR).save(OUT / "placeholder-bar.webp", lossless=True, method=6)
    missing = 0
    for file in sorted(ENTRIES.glob("*.json")):
        if "made_for" not in json.loads(file.read_text(encoding="utf-8")):
            continue
        folder = folders.get(file.stem)
        previews = json.loads((folder / "pack.json").read_text(encoding="utf-8-sig")).get("preview", []) if folder else []
        if not previews:
            print(f"{file.stem}: no preview found")
            missing += 1
            continue
        if not banner.has(folder / previews[0]):
            print(f"{file.stem}: its preview has no PLACEHOLDER bar (python banner.py {file.stem}, in the repository)")
            missing += 1
            continue
        with Image.open(folder / previews[0]) as image:
            small = image.convert("RGB")
        card(small, PARTS.get(file.stem, [])).save(OUT / f"{file.stem}-card.webp", quality=84, method=6)
        small.thumbnail((WIDEST, WIDEST), Image.LANCZOS)
        small.save(OUT / f"{file.stem}.webp", quality=84, method=6)
        print(f"{file.stem}: {small.width} x {small.height}, {(OUT / f'{file.stem}.webp').stat().st_size // 1024} KB")
    return 1 if missing else 0


if __name__ == "__main__":
    sys.exit(main())
