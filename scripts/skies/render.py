"""Renders a photorealistic sky (see sky.c) and develops it like a photograph.

    python3 scripts/skies/render.py OUT.webp WIDTH HEIGHT key=value ...

Needs gcc, numpy and Pillow. No photograph is used at any point.
"""

import os
import subprocess
import sys
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image

HERE = Path(__file__).resolve().parent


def build():
    exe = Path(tempfile.gettempdir()) / f"sky-{int((HERE / 'sky.c').stat().st_mtime)}"
    if not exe.exists():
        subprocess.run(["gcc", "-O3", "-march=native", "-ffast-math", "-fopenmp", "-w", "-o", exe, HERE / "sky.c", "-lm"], check=True)
    return exe


def develop(path, w, h):
    raw = open(path, "rb").read()
    x = np.nan_to_num(np.frombuffer(raw[-w * h * 12:], "<f4").reshape(h, w, 3)[::-1]).copy()
    # A little of the brightest light spreads, as in a lens.
    glow = np.clip(x - 1.2, 0, 8)
    small = glow[: h // 4 * 4, : w // 4 * 4].reshape(h // 4, 4, w // 4, 4, 3).mean((1, 3))
    fy = np.fft.fftfreq(h // 4)[:, None, None]
    fx = np.fft.rfftfreq(w // 4)[None, :, None]
    for radius, share in ((w / 800, 0.10), (w / 160, 0.06)):
        soft = np.exp(-2 * (np.pi * radius) ** 2 * (fx**2 + fy**2))
        blur = np.fft.irfft2(np.fft.rfft2(small, axes=(0, 1)) * soft, s=small.shape[:2], axes=(0, 1))
        x += share * np.stack([np.asarray(Image.fromarray(blur[..., c].astype("f4")).resize((w, h), Image.BILINEAR)) for c in range(3)], -1)
    # The ACES film curve, through its own colour space so highlights go
    # towards white rather than turning odd colours.
    a = np.array([[.59719, .35458, .04823], [.076, .90834, .01566], [.0284, .13383, .83777]])
    b = np.array([[1.60475, -.53108, -.07367], [-.10208, 1.10813, -.00605], [-.00327, -.07276, 1.07602]])
    y = np.maximum(x, 0) @ a.T
    y = (y * (y + .0245786) - .000090537) / (y * (.983729 * y + .4329510) + .238081)
    y = np.clip(y @ b.T, 0, 1) ** (1 / 2.2)
    grain = np.random.default_rng(1).normal(0, .006, (h, w, 1))
    return Image.fromarray((np.clip(y + grain, 0, 1) * 255 + .5).astype("u1"))


if __name__ == "__main__":
    out, w, h, *keys = sys.argv[1:]
    raw = f"{out}.pfm"
    subprocess.run([build(), raw, w, h, *keys], check=True)
    image = develop(raw, int(w), int(h))
    os.remove(raw)
    image.save(out, quality=84)
