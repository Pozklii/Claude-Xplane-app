"""The Royal Air Maroc Arabic title, "الخطوط الملكية المغربية", drawn as pen
strokes.

Each stroke is a centre line (x, y, size) laid over the lettering in the photo
of the real aircraft and inked with a slanted reed-pen nib. The photo holds the
whole title in about 350 px, so tracing its outline (trace_ar.py) kept the
blur: strokes 60% too heavy, loops closed, and the dot of the ghain lost in the
letter. Pen strokes keep the photo's layout and give clean letters.

usage: draw_ar.py <out png>
"""
import sys
import cv2
import numpy as np
from PIL import Image
from scipy.interpolate import CubicSpline, PchipInterpolator

NIB_W, NIB_T, NIB_DEG = 20.0, 0.34, 62.0     # width, thickness/width, slant
DOT = 17.0


STROKES = [        # (x, y, pen size) in 1/16 px of the 800 px photo, right to left
    # al-khutut: alif
    [(2343, 270, 0.72), (2343, 282, 0.82), (2359, 323, 0.89), (2370, 358, 0.50)],
    # lam
    [(2265, 270, 0.73), (2274, 280, 0.83), (2272, 313, 0.91), (2294, 338, 0.70)],
    # kha's head
    [(2185, 329, 0.56), (2192, 318, 0.74), (2217, 322, 1.09), (2255, 326, 1.10),
     (2297, 338, 0.99), (2334, 342, 0.59)],
    # its foot, the base line and waw's head
    [(2334, 342, 0.59), (2302, 345, 1.01), (2219, 350, 1.10), (2120, 356, 1.10),
     (2042, 352, 1.10), (1992, 343, 1.10), (1960, 330, 1.07), (1933, 302, 0.94),
     (1915, 291, 0.69), (1900, 302, 0.79), (1901, 321, 0.72), (1926, 329, 0.79),
     (1955, 336, 0.83)],
    # waw's tail
    [(1952, 335, 0.80), (1959, 354, 1.02), (1931, 363, 0.96), (1901, 368, 0.42),
     (1868, 371, 0.40)],
    # ta, bowl
    [(2040, 352, 0.50), (2050, 324, 0.82), (2097, 312, 0.94), (2127, 315, 1.08),
     (2137, 333, 0.98), (2120, 337, 0.97), (2092, 356, 0.60)],
    # ta, stem
    [(2017, 266, 0.76), (2028, 276, 0.66), (2031, 313, 0.62), (2040, 352, 0.60)],
    # last ta, bowl
    [(1720, 354, 0.40), (1750, 353, 0.48), (1794, 357, 0.88), (1831, 342, 1.10),
     (1854, 323, 1.03), (1838, 312, 1.10), (1808, 309, 0.66), (1778, 333, 0.66),
     (1761, 354, 0.45)],
    # last ta, stem
    [(1736, 264, 0.73), (1740, 273, 0.71), (1757, 308, 0.40), (1761, 354, 0.45)],
    # al-malakiyya: alif
    [(1620, 263, 0.71), (1620, 274, 0.77), (1635, 311, 0.73), (1644, 346, 0.48)],
    # lam into mim, up to the next lam
    [(1538, 262, 0.76), (1549, 272, 0.73), (1556, 304, 0.76), (1576, 310, 1.03),
     (1591, 312, 0.86), (1594, 335, 0.80), (1587, 358, 0.78), (1573, 344, 0.60),
     (1553, 328, 1.10), (1511, 342, 1.10), (1484, 345, 1.10), (1460, 340, 0.66),
     (1437, 313, 0.63)],
    # lam
    [(1424, 263, 0.61), (1426, 269, 0.62), (1432, 303, 0.64), (1443, 323, 0.55)],
    # base line into kaf
    [(1438, 316, 0.60), (1416, 336, 1.10), (1383, 340, 1.10), (1344, 338, 1.10),
     (1311, 322, 0.96), (1277, 308, 1.10), (1249, 292, 0.64), (1215, 266, 0.87),
     (1240, 258, 0.86), (1285, 256, 0.74), (1331, 258, 0.68), (1354, 266, 0.57)],
    # kaf to ya, the long joint and ta marbuta
    [(1289, 313, 0.55), (1273, 330, 1.10), (1250, 332, 1.10), (1227, 324, 0.68),
     (1207, 310, 0.92), (1176, 319, 1.10), (1125, 329, 1.10), (1077, 330, 1.10),
     (1032, 324, 1.04), (999, 306, 0.88), (981, 302, 0.90), (955, 319, 1.03),
     (956, 340, 1.06), (930, 325, 0.66), (924, 301, 0.40)],
    # al-maghribiyya: alif
    [(842, 252, 0.72), (845, 264, 0.81), (864, 300, 0.84), (874, 338, 0.49)],
    # lam into mim, up to ghain's corner
    [(765, 249, 0.76), (773, 258, 0.82), (782, 285, 0.64), (800, 298, 0.89),
     (820, 301, 0.76), (822, 318, 0.71), (814, 343, 0.76), (804, 326, 0.46),
     (775, 313, 0.93), (743, 322, 1.04), (713, 321, 0.93), (678, 308, 1.02),
     (646, 291, 0.86), (614, 269, 0.85)],
    # over the top of ghain and out into ra
    [(614, 269, 0.85), (665, 274, 0.49), (697, 274, 0.90), (719, 282, 0.90),
     (699, 294, 1.05), (661, 297, 0.94), (617, 303, 0.82), (572, 309, 0.96),
     (535, 328, 0.82), (494, 348, 0.40)],
    # ba, ya, the long joint and ta marbuta
    [(514, 259, 0.54), (512, 274, 0.98), (511, 295, 1.06), (485, 286, 0.87),
     (467, 277, 0.77), (437, 287, 1.10), (386, 299, 1.10), (334, 305, 1.10),
     (279, 306, 1.10), (242, 300, 0.83), (214, 285, 0.81), (194, 289, 0.93),
     (184, 318, 0.94), (179, 328, 0.83), (162, 312, 0.46), (152, 294, 0.40)],
]
DOTS = [(2210, 280), (1172, 347), (1208, 352), (937, 260), (974, 257),
        (660, 250), (573, 338), (417, 332), (455, 330), (172, 247),
        (209, 241)]
# The drawn box, in title units. The photo's title, as it was measured for its
# place on the aircraft, spans 148-2388 across and 228-393.7 down in it.
X0, X1, Y0, Y1 = 128, 2408, 220, 396


def nib(size):
    """outline of the pen's tip: a slim lozenge with softened corners"""
    t = np.linspace(0, 2 * np.pi, 40, endpoint=False)
    p = 2 / 3.2
    x = np.sign(np.cos(t)) * np.abs(np.cos(t)) ** p * NIB_W / 2
    y = np.sign(np.sin(t)) * np.abs(np.sin(t)) ** p * NIB_W * NIB_T / 2
    a = -np.radians(NIB_DEG)
    return np.stack([x * np.cos(a) - y * np.sin(a), x * np.sin(a) + y * np.cos(a)], 1) * size


def path(pts):
    p = np.array(pts, float)
    d = np.r_[0, np.cumsum(np.sqrt(np.hypot(*np.diff(p[:, :2], axis=0).T)))]
    s = np.linspace(0, d[-1], max(int(len(p) * 60), 60))
    xy = CubicSpline(d, p[:, :2], bc_type='natural')(s)
    return xy, PchipInterpolator(d, p[:, 2])(s)


def draw(im, strokes, dots, k):
    """ink strokes and dots into a uint8 array, k px per title unit"""
    fill = lambda q: cv2.fillConvexPoly(im, np.round((q - [X0, Y0]) * k * 16).astype(np.int32),
                                        255, cv2.LINE_8, 4)
    for st in strokes:
        xy, w = path(st)
        prev = None
        for c, s in zip(xy, w):
            n = nib(s) + c
            if prev is not None:        # sweep the nib from its last place to this one
                fill(cv2.convexHull(np.r_[prev, n].astype(np.float32))[:, 0])
            prev = n
    r = DOT / 2 * 1.18
    a = np.radians([-62, 28, 118, 208])
    for x, y, *_ in dots:
        fill(np.stack([x + r * np.cos(a), y + r * np.sin(a)], 1))
    return im


def render(k, strokes=None, dots=None, ss=4):
    """coverage at k px per title unit"""
    w, h = int((X1 - X0) * k), int((Y1 - Y0) * k)
    im = draw(np.zeros((h * ss, w * ss), np.uint8), STROKES if strokes is None else strokes,
              DOTS if dots is None else dots, k * ss)
    return Image.fromarray(im).resize((w, h), Image.BOX)


if __name__ == '__main__':
    al = render(2.6)
    out = Image.new('RGBA', al.size, (200, 16, 46, 255))
    out.putalpha(al)
    out.save(sys.argv[1])
    print(sys.argv[1], out.size)
