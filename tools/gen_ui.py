"""Original UI art: parchment panel and navy buttons with antique-gold frames. Usage: python tools/gen_ui.py"""
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import png  # noqa: E402

OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "assets", "ui")
os.makedirs(OUT, exist_ok=True)
rng = np.random.default_rng(4)


def noise(h, w, cell):
    g = rng.random((h // cell + 3, w // cell + 3))
    y, x = np.mgrid[0:h, 0:w] / cell
    iy, ix = y.astype(int), x.astype(int)
    fy, fx = y - iy, x - ix
    fy, fx = fy * fy * (3 - 2 * fy), fx * fx * (3 - 2 * fx)
    top = g[iy, ix] * (1 - fx) + g[iy, ix + 1] * fx
    bot = g[iy + 1, ix] * (1 - fx) + g[iy + 1, ix + 1] * fx
    return top * (1 - fy) + bot * fy


def frame(img, inset, width, colour, alpha=1.0):
    h, w, _ = img.shape
    y, x = np.mgrid[0:h, 0:w]
    edge = np.minimum(np.minimum(x, w - 1 - x), np.minimum(y, h - 1 - y))
    m = (edge >= inset) & (edge < inset + width)
    shade = 0.8 + 0.35 * noise(h, w, 7)
    img[m, :3] = img[m, :3] * (1 - alpha) + np.outer(shade[m], colour) * alpha
    img[m, 3] = 255


def corners(img, at, size, colour):
    """Diamond with scroll arcs in each corner."""
    h, w, _ = img.shape
    y, x = np.mgrid[0:h, 0:w]
    for cy, sy in ((at, 1), (h - 1 - at, -1)):
        for cx, sx in ((at, 1), (w - 1 - at, -1)):
            u, v = (x - cx) * sx, (y - cy) * sy
            diamond = (np.abs(u) + np.abs(v)) < size * 0.55
            arc = (np.abs(np.hypot(u - size, v - size) - size) < 1.6) & (u < size) & (v < size) & (u > -2) & (v > -2)
            dots = (np.hypot(u - size * 1.6, v) < 2.4) | (np.hypot(u, v - size * 1.6) < 2.4)
            m = diamond | arc | dots
            img[m, :3] = colour
            img[m, 3] = 255


GOLD = np.array([186, 148, 84.0])
BRIGHT = np.array([232, 201, 132.0])


def panel():
    """Dark translucent slate with an antique gold frame."""
    h = w = 384
    n = 0.6 * noise(h, w, 96) + 0.4 * noise(h, w, 4)
    img = np.zeros((h, w, 4))
    img[..., :3] = np.array([13, 18, 36.0]) * (0.75 + 0.5 * n)[..., None]
    img[..., 3] = 222
    frame(img, 0, 3, GOLD)
    frame(img, 8, 1, GOLD * 0.8)
    corners(img, 18, 18, GOLD)
    png.write(os.path.join(OUT, "panel.png"), img)


def button(name, top, bottom, line):
    h, w = 64, 256
    img = np.zeros((h, w, 4))
    t = np.linspace(0, 1, h)[:, None, None]
    img[..., :3] = np.array(top) * (1 - t) + np.array(bottom) * t
    img[..., :3] *= (0.9 + 0.2 * noise(h, w, 4))[..., None]
    img[..., 3] = 242
    frame(img, 0, 2, line)
    frame(img, 5, 1, line * 0.7)
    corners(img, 9, 9, line)
    png.write(os.path.join(OUT, name + ".png"), img)


panel()
button("button", [30, 40, 76], [11, 16, 36], GOLD)
button("button_hover", [46, 60, 108], [18, 26, 56], BRIGHT)
button("button_down", [120, 88, 34], [70, 48, 18], BRIGHT)
print("UI DONE")
