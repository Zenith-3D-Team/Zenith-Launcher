"""Makes the launcher's gear out of the one in Zenith's logo (client/assets/branding/logo-flat.png), and the Settings icon
with the same outline. Only after a change of the logo; it needs numpy, scipy and Pillow.

  python launcher/tools/gear.py

The logo's gear is 308 px high and shown larger than that. So its outline is measured, all eight teeth together, and drawn
new and sharp; the metal inside it is the logo's own. It is by David (Vasillo): launcher/app/assets/branding/README.md.
"""

from __future__ import annotations

import math
import pathlib

import numpy as np
from PIL import Image
from scipy.ndimage import distance_transform_edt, map_coordinates

ROOT = pathlib.Path(__file__).resolve().parents[2]
LOGO = ROOT / "client/assets/branding/logo-flat.png"
OUT = ROOT / "launcher/app/assets/branding/gear.png"
ICON = ROOT / "launcher/app/assets/pages/settings.svg"
FROM = 1290  # px: where the gear begins in the logo
CENTRE = (155.4, 153.6)  # of the gear, in what is cut out: where turning it by an eighth changes least
SIDE = 512
TIP = 0.492  # of SIDE: from the middle to the end of a tooth (ui/stage.gd sets them apart by it)
TOOTH = math.pi / 4


def outline(alpha: np.ndarray) -> tuple[np.ndarray, np.ndarray, float]:
    """Angles from a tooth's middle to the next gap's, how far the gear reaches there, and the hole's radius, in px."""
    angles = np.linspace(0, TOOTH / 2, 226)
    r = np.arange(40, 160, 0.05)
    seen = np.zeros((len(angles), len(r)))
    for tooth in range(8):
        for side in (1, -1):
            t = tooth * TOOTH + side * angles
            seen += map_coordinates(alpha, [CENTRE[1] + np.outer(np.sin(t), r), CENTRE[0] + np.outer(np.cos(t), r)], order=1) / 16
    solid = seen > 0.5
    return angles, np.array([r[row.nonzero()[0][-1]] for row in solid]), float(np.median([r[row.nonzero()[0][0]] for row in solid]))


def picture(cut: np.ndarray, angles: np.ndarray, reach: np.ndarray, hole: float) -> Image.Image:
    scale = SIDE * TIP / reach[0]
    # Colour first goes on past the old edge, so that none of what was behind the logo comes in.
    near = distance_transform_edt(cut[..., 3] < 250, return_distances=False, return_indices=True)
    colour = cut[..., :3][near[0], near[1]].astype(float)
    y, x = np.mgrid[0:SIDE, 0:SIDE]
    at = [CENTRE[1] + (y + 0.5 - SIDE / 2) / scale, CENTRE[0] + (x + 0.5 - SIDE / 2) / scale]
    rgb = np.stack([map_coordinates(colour[..., i], at, order=3, mode="nearest") for i in range(3)], -1)
    many = 4
    y, x = (np.mgrid[0:SIDE * many, 0:SIDE * many] + 0.5) / many - SIDE / 2
    angle = np.abs((np.arctan2(y, x) + TOOTH / 2) % TOOTH - TOOTH / 2)
    far = np.hypot(x, y)
    inside = (far <= np.interp(angle, angles, reach) * scale) & (far >= hole * scale)
    alpha = inside.reshape(SIDE, many, SIDE, many).mean((1, 3)) * 255
    return Image.fromarray(np.dstack([rgb, alpha]).clip(0, 255).round().astype(np.uint8), "RGBA")


def icon(reach: np.ndarray, angles: np.ndarray, hole: float) -> str:
    """The same gear as a line, in 24 x 24 like the other pages' icons."""
    tip, middle = 9.9, 12.0
    size = tip / reach[0]
    corners = [math.radians(a) for a in (5.2, 6.9, 10.4, 13.0)]  # the tooth's end, its corner, its foot, the ring
    points = [(a, float(np.interp(a, angles, reach)) * size) for a in corners]
    path = []
    for tooth in range(8):
        for sign, some in ((-1, points[::-1]), (1, points)):
            path += [(middle + r * math.cos(tooth * TOOTH + sign * a), middle + r * math.sin(tooth * TOOTH + sign * a)) for a, r in some]
    line = "M" + "L".join(f"{x:.2f} {y:.2f}" for x, y in path) + "Z"
    return ('<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="1.9" '
            f'stroke-linecap="round" stroke-linejoin="round"><path d="{line}"/><circle cx="12" cy="12" r="{hole * size * 0.86:.2f}"/></svg>\n')


def main() -> None:
    logo = Image.open(LOGO).convert("RGBA")
    cut = np.asarray(logo.crop((FROM, 0, *logo.size)))
    angles, reach, hole = outline(cut[..., 3] / 255)
    OUT.parent.mkdir(exist_ok=True)
    picture(cut, angles, reach, hole).save(OUT, optimize=True)
    ICON.write_text(icon(reach, angles, hole), encoding="utf-8", newline="\n")
    print(f"{OUT.name}: {OUT.stat().st_size / 1000:.0f} KB; a tooth reaches {reach[0]:.1f} px, the ring {reach[-1]:.1f}, the hole {hole:.1f}")


if __name__ == "__main__":
    main()
