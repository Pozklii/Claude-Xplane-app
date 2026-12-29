"""The landing page's sky: a real photograph, cut to shape for the page.

The photo is Poly Haven's 360-degree "Kloofendal 48d Partly Cloudy (Pure
Sky)" by Greg Zaal and Jarod Guest, which is CC0 (free for any use, no
credit needed): https://polyhaven.com/a/kloofendal_48d_partly_cloudy_puresky
Download its tone-mapped JPG, then (needs numpy and Pillow):

    python3 scripts/skies/photo.py <the JPG>

writes public/sky/photo/kloofendal.webp and kloofendal-tall.webp: flat views
out of the panorama, a little deeper in tone so white text reads on them.
"""
import sys

import numpy as np
from PIL import Image

Image.MAX_IMAGE_PIXELS = None
LUMA = np.array([0.3, 0.59, 0.11], "f4")
# name: width, height, direction (0-1 round the panorama), half-width of the
# view (as a tangent)
VIEWS = {
    "kloofendal": (2880, 1696, 0.13, 0.95),
    "kloofendal-tall": (1080, 2160, 0.108, 0.33),
}


def view(pano, width, height, direction, reach):
    rows, cols = pano.shape[0], pano.shape[1]
    x = (np.arange(width) + 0.5 - width / 2) / (width / 2) * reach
    # From just above the horizon upwards.
    y = 0.012 + (height - np.arange(height) - 0.5) / (width / 2) * reach
    x, y = np.meshgrid(x, y)
    u = ((np.arctan(x) / (2 * np.pi) + direction) % 1) * cols - 0.5
    v = (0.5 - np.arctan2(y, np.hypot(1, x)) / np.pi) * rows - 0.5
    x0, y0 = np.floor(u).astype(int), np.floor(v).astype(int)
    fx, fy = (u - x0)[..., None].astype("f4"), (v - y0)[..., None].astype("f4")
    y1, x1 = np.clip(y0 + 1, 0, rows - 1), (x0 + 1) % cols
    y0, x0 = np.clip(y0, 0, rows - 1), x0 % cols
    top = pano[y0, x0] * (1 - fx) + pano[y0, x1] * fx
    low = pano[y1, x0] * (1 - fx) + pano[y1, x1] * fx
    return (top * (1 - fy) + low * fy) / 255


def light_of(image):
    light = image**2.2 * np.array([0.96, 1.10, 0.96], "f4")
    return light, (light @ LUMA)[..., None]


def tone(image):
    """The first view's exposure, used for all of them so they match."""
    _, luma = light_of(image)
    white = np.percentile(luma, 99.6)
    middle = np.median(np.clip(luma / white, 0, 1.15))
    curve = min(1.3, np.log(0.17 / 0.8) / np.log(middle))
    return white, curve, 0.8 * (0.17 / (0.8 * middle**curve)) ** 0.8


def grade(image, white, curve, gain):
    light, luma = light_of(image)
    toned = np.clip(luma / white, 0, 1.15) ** curve * gain
    colour = 1 + (np.clip(light / np.maximum(luma, 1e-4), 0, 3) - 1) * 1.3
    out = toned * np.clip(colour, 0, 4)
    out = out / (1 + np.clip(out - 0.6, 0, None) * 0.7)
    return np.clip(out, 0, 1) ** (1 / 2.2)


pano = np.asarray(Image.open(sys.argv[1]).convert("RGB"))
rng = np.random.default_rng(1)
exposure = tone(view(pano, *VIEWS["kloofendal"]))
for name, shape in VIEWS.items():
    out = grade(view(pano, *shape), *exposure)
    # A touch of noise, so the smooth sky doesn't band.
    out = (out * 255 + rng.random(out.shape)).clip(0, 255).astype("u1")
    Image.fromarray(out).save(
        f"public/sky/photo/{name}.webp", quality=82, method=6
    )
