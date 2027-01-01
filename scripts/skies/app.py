"""The signed-in pages' skies: four for each time of day (app-sky.tsx).

Cut from Poly Haven's 360-degree skies (CC0: free for any use, no credit
needed). Download each one's tone-mapped JPG (the names in SKIES, with
"_puresky.jpg" after them) into a folder, then, with numpy and Pillow:

    python3 scripts/skies/app.py <the folder> [names, or all of them]

writes public/sky/app/<name>.webp, and <name>-tall.webp for phones.
"""
import sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter

from photo import grade, light_of, view

# name: photo, which way the wide and tall views face, where the bottom edge
# is above the horizon, colour balance, curve, colour, brightness. A low sun
# or moon is kept to the right, clear of the cards in the middle.
SKIES = {
    "m1": ("qwantani_dusk_2", 0.53, 0.53, 0.02, (1.03, 1, 0.98), 1.7, 1.8, 0.46),
    "m2": ("syferfontein_1d_clear", 0.505, 0.57, 0, (1.05, 1, 0.97), 1.5, 1.5, 0.5),
    "m3": ("rosendal_park_sunset", 0.52, 0.55, 0, (1.04, 1, 0.98), 1.6, 1.5, 0.5),
    "m4": ("kloppenheim_06", 0.505, 0.57, 0, (1.04, 1, 0.97), 1.6, 1.4, 0.55),
    "d1": ("kloofendal_48d_partly_cloudy", 0.13, 0.108, 0.012, (0.96, 1.1, 0.96), 1.3, 1.3, 0.62),
    "d2": ("sunflowers", 0.35, 0.33, 0, (0.97, 1, 1.06), 1.5, 1.4, 0.55),
    "d3": ("rustig_koppie", 0.38, 0.38, 0, (1, 1.04, 0.98), 1.3, 1.1, 0.55),
    "d4": ("table_mountain_1", 0.42, 0.42, 0.05, (1, 1.03, 1), 1.5, 1.1, 0.55),
    "e1": ("belfast_sunset", 0.6, 0.6, 0, (1.08, 1, 0.94), 1.9, 1.9, 0.6),
    "e2": ("industrial_sunset_02", 0.505, 0.57, 0, (1.1, 1, 0.94), 1.8, 1.5, 0.5),
    "e3": ("industrial_sunset", 0.57, 0.58, 0, (1.1, 1, 0.95), 1.8, 1.7, 0.55),
    "e4": ("drackenstein_quarry", 0.54, 0.6, 0, (1.1, 1, 0.9), 1.9, 1.6, 0.5),
    "n1": ("qwantani_moonrise", 0.3, 0.3, 0.3, (0.95, 1, 1.05), 1.7, 1.1, 0.2),
    "n2": ("qwantani_night", 0.14, 0.14, 0.3, (0.72, 0.95, 1.6), 2, 0.9, 0.28),
    "n3": ("kloppenheim_07", 0.56, 0.56, 0.1, (0.8, 0.97, 1.35), 1.9, 1, 0.22),
    "n4": ("qwantani_moonrise", 0.505, 0.57, 0, (0.95, 1, 1.05), 1.9, 1.1, 0.34),
}
# Darker towards the top, behind the page's title: by how much.
SHADE = {"d2": 0.5, "d4": 0.5, "m4": 0.35, "e2": 0.15, "e4": 0.25, "n3": 0.2}
# Stars, which would speckle the title's text, thinned out up there.
STARRY = {"n1", "n2", "n4"}


def make(job):
    name, folder = job
    source, wide, tall, base, balance, curve, colour, gain = SKIES[name]
    pano = Image.open(folder / f"{source}_puresky.jpg").convert("RGB")
    if pano.width > 8192:
        pano = pano.resize((8192, 4096), Image.LANCZOS)
    pano = np.asarray(pano)
    photo = {"balance": balance, "curve": curve, "colour": colour}
    rng = np.random.default_rng(1)
    white = None
    for file, width, height, facing, reach in (
        (name, 2560, 1508, wide, 0.95),
        (f"{name}-tall", 960, 1920, tall, 0.33),
    ):
        image = view(pano, width, height, facing, reach, base)
        if white is None:
            white = np.percentile(light_of(image, photo)[1], 99.3)
        out = grade(image, photo, white, curve, gain)
        # 1 at the top, 0 from 45% of the way down.
        top = np.clip(1 - np.arange(height) / (height * 0.45), 0, 1)
        top = (top * top * (3 - 2 * top))[:, None, None]
        out *= 1 - SHADE.get(name, 0) * top
        if name in STARRY:
            plain = Image.fromarray((out * 255).astype("u1"))
            plain = plain.filter(ImageFilter.MedianFilter(9))
            plain = plain.filter(ImageFilter.GaussianBlur(4))
            fade = np.clip(top * 2, 0, 0.8)
            out = out * (1 - fade) + np.asarray(plain) / 255 * fade
        # A touch of noise, so the smooth sky doesn't band.
        out = (out * 255 + rng.random(out.shape)).clip(0, 255).astype("u1")
        Image.fromarray(out).save(
            f"public/sky/app/{file}.webp", quality=78, method=5
        )


if __name__ == "__main__":
    folder = Path(sys.argv[1])
    Path("public/sky/app").mkdir(parents=True, exist_ok=True)
    jobs = [(name, folder) for name in sys.argv[2:] or SKIES]
    with ProcessPoolExecutor(3) as pool:
        list(pool.map(make, jobs))
