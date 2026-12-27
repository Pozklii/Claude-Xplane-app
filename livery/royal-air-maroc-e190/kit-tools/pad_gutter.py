"""Give every part of a finished texture a wide, solid border in its own colour.

The kit pads its parts with about 3 texels (4K) and leaves the rest of the
gutter transparent. Up close that is enough, but X-Plane draws distant parts
from ever smaller copies of the texture, and in those the see-through gutter
reaches into the parts' edges: dashed dark lines along the fin's leading edge,
the stabilisers, the tail cone's seams and the edge of the belly fairing.

Here each gutter texel within REACH of a part takes the colour of the nearest
texel on it and is made opaque. Nothing on the mesh changes, nor does
anything packed into the gutters: the border stops just short of other parts
and well short of the placards, whose see-through surrounds are on the model.
White left at a coloured part's edge by the kit's padding is recoloured too.

usage: pad_gutter.py <texture png> <kit base 4k png> <out png> <wireframe png> [...]
"""
import os, sys
import cv2
import numpy as np
from PIL import Image
from scipy import ndimage

Image.MAX_IMAGE_PIXELS = None
REACH = 32                       # 4K texels: solid down to the 1/16 size copy and beyond
PLACARD_GAP = 8
# placards and stencils packed into the fuselage texture (U0, V0, U1, V1, 4K)
PLACARDS = [(2480, 600, 3930, 1380), (3950, 200, 4096, 1000), (700, 2780, 1020, 3380)]

tex_path, base_path, out_path, *wires = sys.argv[1:]
tex = np.array(Image.open(tex_path).convert('RGBA'))
k = tex.shape[0] // 4096
base_a = np.asarray(Image.open(base_path).convert('RGBA'))[..., 3]

line = np.zeros((4096, 4096), bool)
for w in wires:
    a = np.asarray(Image.open(w).convert('RGBA')).astype(np.int16)
    line |= (a[..., 3] > 60) & (a[..., 2] - a[..., 0] > 30)
inside = ndimage.binary_fill_holes(line)
solid = base_a >= 240
part = inside & solid                                       # drawn on the model
# The skin's edge at the wing cut-outs has no outline: solid areas that carry
# mesh lines and reach further than the kit's padding does are skin as well.
lab, n = ndimage.label(solid)
meshed = np.r_[False, ndimage.sum(line, lab, range(1, n + 1)) >= 200]
beyond = meshed[lab] & (ndimage.distance_transform_edt(~part) > 6)
part |= ndimage.binary_dilation(beyond, np.ones((3, 3), bool), iterations=6) & solid

dist = ndimage.distance_transform_edt(~part)
# Glass and lamp lenses are drawn part see-through on purpose, and the kit's
# wireframe leaves some of them out: every such area is kept, but for long thin
# strips without a mesh line, which are leftovers of the kit's own padding (one
# runs along each side of the fin's leading edge).
half = (base_a >= 8) & (base_a < 240)
lab, n = ndimage.label(ndimage.binary_opening(half, np.ones((4, 4), bool)))
strip = np.zeros(n + 1, bool)
for i, s in enumerate(ndimage.find_objects(lab), 1):
    r = np.pad(lab[s] == i, 1)
    width = 2 * ndimage.distance_transform_edt(r).max()
    strip[i] = np.hypot(*r.shape) > 10 * width and not (line[s] & r[1:-1, 1:-1]).any()
soft = ndimage.binary_dilation((lab > 0) & ~strip[lab], iterations=3)
clear = base_a < 8
clear |= half & ~soft & ~line
other = (solid & ~part & (dist > 6)) | soft
d_other = ndimage.distance_transform_edt(~other)

# See-through areas inside the outlines. With mesh lines across, the model
# itself is drawn see-through there: kept. A plain opening in one part (a
# window, a pipe's bore) is kept too. The rest are gaps between parts, gutter
# like any other: they touch two parts or wrap round one.
lab, n = ndimage.label(inside & clear)
isle, _ = ndimage.label(part)
gutter = ~inside
for i, s in enumerate(ndimage.find_objects(lab), 1):
    s = tuple(slice(max(q.start - 6, 0), q.stop + 6) for q in s)
    r = lab[s] == i
    area = r.sum()
    if area < 150 or (line[s] & r).sum() >= 40:
        continue
    touch = isle[s][ndimage.binary_dilation(r, iterations=5) & part[s]]
    parts = (np.bincount(touch)[1:] > 20).sum() if len(touch) else 0
    pts = cv2.convexHull(np.argwhere(r).astype(np.int32))
    if parts > 1 or area < 0.85 * cv2.contourArea(pts):
        gutter[s] |= ndimage.binary_dilation(r, iterations=5)       # and its soft rim
off = gutter & ~part & ~line & ~soft

room = (dist <= REACH) & (d_other > 1)
if os.path.basename(base_path).startswith('fus'):
    # a placard is a small rectangle on the model: keep clear of all of it
    lab, n = ndimage.label(base_a >= 8)
    loose = np.r_[False, ndimage.sum(line, lab, range(1, n + 1)) < 200][lab]
    for u0, v0, u1, v1 in PLACARDS:
        s = np.s_[v0:v1, u0:u1]
        ink, _ = ndimage.label(ndimage.binary_dilation(loose[s], np.ones((3, 3), bool), iterations=3))
        for q in ndimage.find_objects(ink):
            q = tuple(slice(max(t.start + 3 - PLACARD_GAP, 0), t.stop - 3 + PLACARD_GAP) for t in q)
            room[s][q] = False

alpha = tex[..., 3].reshape(4096, k, 4096, k).min((1, 3))
now = tex[::k, ::k, :3].astype(np.int16)


def nearest(src):
    """row and column of the nearest texel of src, for every texel"""
    return ndimage.distance_transform_edt(~src, return_distances=False, return_indices=True)


# white and grey left in the padding just outside a coloured part of the skin
d_mesh = ndimage.distance_transform_edt(~(inside & solid))
iy, ix = nearest(inside & solid & (alpha == 255))
stray = ((d_mesh <= 6) & ~inside & ~line & (np.ptp(now, 2) < 30) & (now.max(2) > 90)
         & (np.ptp(now[iy, ix], 2) > 80))
if os.path.basename(base_path).startswith('fus'):
    # only the thin rim the paint mask leaves out, not the parts packed next to it
    mask = Image.open(os.path.join(os.path.dirname(base_path), 'fus__paintmask.png'))
    rest = solid & (np.asarray(mask.convert('L').resize((4096, 4096), 0)) < 128)
    stray &= rest & ~ndimage.binary_opening(rest, np.ones((5, 5), bool))
else:
    stray &= now.min(2) >= 225

iy, ix = nearest(part & (alpha == 255) & ~stray)
fill = stray | (off & room & (alpha < 240) & (clear | (dist <= 6)))
# the part's own last texel, blurred into the gutter when the kit art was enlarged
fill |= part & ~line & ~soft & (alpha < 255) & ndimage.binary_dilation(fill, np.ones((3, 3), bool))
v, u = np.nonzero(fill)
sv, su = iy[v, u] * k, ix[v, u] * k
for dy in range(k):
    for dx in range(k):
        tex[v * k + dy, u * k + dx, :3] = tex[sv + dy, su + dx, :3]
        tex[v * k + dy, u * k + dx, 3] = 255
Image.fromarray(tex, 'RGBA').save(out_path, compress_level=6)
print(f'saved {out_path}: {len(v)} gutter texels (4K) made solid')
