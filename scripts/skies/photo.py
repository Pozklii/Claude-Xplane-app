"""The landing page's sky: a real photograph, cut to shape for the page.

The photos are Poly Haven's 360-degree skies, which are CC0 (free for any
use, no credit needed). Download one's tone-mapped JPG from its page, then
(needs numpy and Pillow):

    python3 scripts/skies/photo.py <a name in PHOTOS> <the JPG>

writes public/sky/photo/<name>.webp and <name>-tall.webp (for phones): flat
views out of the panorama, a little deeper in tone so white text reads on
them.
"""
import sys

import numpy as np
from PIL import Image

Image.MAX_IMAGE_PIXELS = None
LUMA = np.array([0.3, 0.59, 0.11], "f4")
PHOTOS = {
    # By Greg Zaal: https://polyhaven.com/a/cloud_layers
    "cloud-layers": {
        # Which way each view faces (0-1 round the panorama).
        "wide": 0.36,
        "tall": 0.31,
        # Where its bottom edge is, as a tangent above the horizon: clear of
        # anything on the ground.
        "base": 0.12,
        "balance": (1, 1, 1),
        "curve": 1.6,
        "colour": 1.4,
    },
    # By Greg Zaal and Jarod Guest:
    # https://polyhaven.com/a/kloofendal_48d_partly_cloudy_puresky
    "kloofendal": {
        "wide": 0.13,
        "tall": 0.108,
        "base": 0.012,
        "balance": (0.96, 1.10, 0.96),
        "curve": 1.3,
        "colour": 1.3,
    },
}


def view(pano, width, height, direction, reach, base):
    rows, cols = pano.shape[0], pano.shape[1]
    x = (np.arange(width) + 0.5 - width / 2) / (width / 2) * reach
    y = base + (height - np.arange(height) - 0.5) / (width / 2) * reach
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


def light_of(image, photo):
    light = image**2.2 * np.array(photo["balance"], "f4")
    return light, (light @ LUMA)[..., None]


def tone(image, photo):
    """The wide view's exposure, used for both so they match."""
    _, luma = light_of(image, photo)
    white = np.percentile(luma, 99.6)
    middle = np.median(np.clip(luma / white, 0, 1.15))
    curve = min(photo["curve"], np.log(0.17 / 0.8) / np.log(middle))
    return white, curve, 0.8 * (0.17 / (0.8 * middle**curve)) ** 0.8


def grade(image, photo, white, curve, gain):
    light, luma = light_of(image, photo)
    toned = np.clip(luma / white, 0, 1.15) ** curve * gain
    colour = np.clip(light / np.maximum(luma, 1e-4), 0, 3)
    colour = 1 + (colour - 1) * photo["colour"]
    out = toned * np.clip(colour, 0, 4)
    out = out / (1 + np.clip(out - 0.6, 0, None) * 0.7)
    return np.clip(out, 0, 1) ** (1 / 2.2)


if __name__ == "__main__":
    name, source = sys.argv[1:]
    photo = PHOTOS[name]
    pano = np.asarray(Image.open(source).convert("RGB"))
    wide = view(pano, 2880, 1696, photo["wide"], 0.95, photo["base"])
    tall = view(pano, 1080, 2160, photo["tall"], 0.33, photo["base"])
    exposure = tone(wide, photo)
    rng = np.random.default_rng(1)
    for file, image in ((name, wide), (f"{name}-tall", tall)):
        out = grade(image, photo, *exposure)
        # A touch of noise, so the smooth sky doesn't band.
        out = (out * 255 + rng.random(out.shape)).clip(0, 255).astype("u1")
        Image.fromarray(out).save(
            f"public/sky/photo/{file}.webp", quality=82, method=6
        )
