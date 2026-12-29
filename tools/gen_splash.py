"""Startup art: the logo over a castle at midnight. Used for the boot splash and the opening screen.
Usage (after gen_logo.py): blender --background --factory-startup --python tools/gen_splash.py"""
import os
import sys

import bpy
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import gen_icon as I  # noqa: E402

W, H = 1600, 900
BRANDING = os.path.join(I.ROOT, "assets", "branding")


def over(base, layer, x, y):
    h, w = layer.shape[:2]
    y0, x0 = max(y, 0), max(x, 0)
    y1, x1 = min(y + h, base.shape[0]), min(x + w, base.shape[1])
    part = layer[y0 - y:y1 - y, x0 - x:x1 - x]
    a = part[..., 3:]
    base[y0:y1, x0:x1] = base[y0:y1, x0:x1] * (1 - a) + part[..., :3] * a


def main():
    img = I.sky(1600)[260:260 + H].copy()  # midnight and stars
    # the game's own castle and mountains (assets/branding/castle.png), relit for night
    shot = bpy.data.images.load(os.path.join(BRANDING, "castle.png"))
    a = np.empty(W * H * 4, dtype=np.float32)
    shot.pixels.foreach_get(a)
    a = a.reshape(H, W, 4)[::-1].copy()
    rgb = a[..., :3]
    y, x = np.mgrid[0:H, 0:W].astype(np.float32)
    keep = np.exp(-(((x - 790) / 230.0) ** 2 + ((y - 690) / 260.0) ** 2))[..., None]  # moonlit keep, dim country
    night = rgb * (np.array([0.13, 0.18, 0.34], np.float32) * (1 - keep) + np.array([0.42, 0.34, 0.36], np.float32) * keep)
    lum = rgb.mean(axis=2)
    slit = (lum < 0.36) & (rgb[..., 2] >= rgb[..., 0]) & (x > 620) & (x < 960) & (y > 755) & (y < 830)
    night[slit] = (1.0, 0.68, 0.26)
    night += I.blur((slit[..., None] * np.array([0.8, 0.45, 0.12], np.float32)).astype(np.float32), 5) * 0.8
    over(img, np.dstack([night, a[..., 3]]), 0, 30)
    img *= (1.0 - 0.45 * np.clip((np.hypot((x - 800) / 1.5, y - 420) - 320) / 420, 0, 1))[..., None]

    # a soft shadow keeps the centred logo clear of the towers behind it
    img *= (1.0 - 0.55 * np.exp(-(((x - 800) / 330.0) ** 2 + ((y - 450) / 210.0) ** 2)))[..., None]

    logo = bpy.data.images.load(os.path.join(BRANDING, "logo.png"))
    lw, lh = 720, 450  # centred: wide phones crop the top and bottom equally
    logo.scale(lw, lh)
    px = np.empty(lw * lh * 4, dtype=np.float32)
    logo.pixels.foreach_get(px)
    over(img, px.reshape(lh, lw, 4)[::-1].copy(), (W - lw) // 2, (H - lh) // 2)

    out = bpy.data.images.new("splash", W, H, alpha=False)
    q = np.ones((H, W, 4), dtype=np.float32)
    q[..., :3] = np.clip(img, 0, 1)[::-1]
    out.pixels.foreach_set(q.ravel())
    out.filepath_raw = os.path.join(BRANDING, "splash.png")
    out.file_format = "PNG"
    out.save()
    print("SPLASH DONE")


main()
