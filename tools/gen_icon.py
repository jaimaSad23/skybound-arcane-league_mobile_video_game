"""App icon: antique broom across a luminous ring, castle against a midnight sky. Master, launcher and adaptive layers.
Usage: blender --background --factory-startup --python tools/gen_icon.py"""
import math
import os
import random
import sys

import bpy
import numpy as np
from mathutils import Matrix, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
OUT = os.path.join(ROOT, "assets", "icon")
os.makedirs(OUT, exist_ok=True)
TEMP = bpy.app.tempdir
random.seed(12)

LOOK = {"wood": ((0.23, 0.09, 0.03), 0.0, 0.3, "wood_albedo.jpg"), "gold": ((0.9, 0.6, 0.22), 1.0, 0.28, None),
        "leather_dark": ((0.09, 0.035, 0.015), 0.0, 0.45, None), "bristle": ((0.34, 0.19, 0.07), 0.0, 0.5, None)}


def material(name, rgb, metal=0.0, rough=0.5, emit=None, strength=0.0, image=None):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nodes, links = m.node_tree.nodes, m.node_tree.links
    b = nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = rgb + (1,)
    b.inputs["Metallic"].default_value = metal
    b.inputs["Roughness"].default_value = rough
    if emit:
        b.inputs["Emission Color"].default_value = emit + (1,)
        b.inputs["Emission Strength"].default_value = strength
    if image:
        tc = nodes.new("ShaderNodeTexCoord")
        mp = nodes.new("ShaderNodeMapping")
        mp.inputs["Scale"].default_value = (5, 0.6, 5)
        tex = nodes.new("ShaderNodeTexImage")
        tex.image = bpy.data.images.load(os.path.join(ROOT, "assets", "textures", image))
        tex.projection = "BOX"
        mix = nodes.new("ShaderNodeMix")
        mix.data_type = "RGBA"
        mix.blend_type = "MULTIPLY"
        mix.inputs[0].default_value = 1.0
        mix.inputs[7].default_value = (1.0, 0.62, 0.42, 1)
        links.new(tc.outputs["Object"], mp.inputs["Vector"])
        links.new(mp.outputs["Vector"], tex.inputs["Vector"])
        links.new(tex.outputs["Color"], mix.inputs[6])
        links.new(mix.outputs[2], b.inputs["Base Color"])
    return m


def scene(size, transparent):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    cam = bpy.data.objects.new("C", bpy.data.cameras.new("C"))
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = 4.0
    cam.location = (0, -20, 0)
    cam.rotation_euler = (math.pi / 2, 0, 0)
    sc.collection.objects.link(cam)
    sc.camera = cam
    for energy, color, rot in ((3.2, (1.0, 0.72, 0.42), (0.9, 0, 0.9)), (2.2, (0.4, 0.55, 1.0), (1.3, 0, -1.9)),
                               (1.0, (1.0, 0.95, 0.85), (1.25, 0, -0.2))):
        light = bpy.data.objects.new("L", bpy.data.lights.new("L", "SUN"))
        light.data.energy, light.data.color, light.rotation_euler = energy, color, rot
        sc.collection.objects.link(light)
    world = bpy.data.worlds.new("W")
    world.use_nodes = True
    bg = world.node_tree.nodes["Background"]
    bg.inputs[0].default_value = (0.12, 0.1, 0.16, 1)
    bg.inputs[1].default_value = 0.8
    sc.world = world
    sc.render.engine = "CYCLES"
    sc.cycles.samples = 48
    sc.render.film_transparent = True
    sc.view_settings.view_transform = "Standard"
    sc.render.resolution_x = sc.render.resolution_y = size
    sc.render.image_settings.color_mode = "RGBA"
    return sc


def render(sc):
    path = os.path.join(TEMP, "layer.png")
    sc.render.filepath = path
    bpy.ops.render.render(write_still=True)
    img = bpy.data.images.load(path, check_existing=False)
    n = img.size[0]
    px = np.empty(n * n * 4, dtype=np.float32)
    img.pixels.foreach_get(px)
    return px.reshape(n, n, 4)[::-1].copy()


def add(ob, mat):
    ob.data.materials.clear()
    ob.data.materials.append(mat)


def orb(x, y, z, size, gold, feather):
    """Golden winged orb: engraved sphere with two fans of layered feathers."""
    def ball(loc, scale, mat, rot=(0, 0, 0), sub=4):
        bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=sub, radius=1.0, location=loc, rotation=rot)
        o = bpy.context.object
        o.scale = scale
        add(o, mat)
        bpy.ops.object.shade_smooth()

    ball((x, y, z), (size,) * 3, gold, sub=5)
    for tilt in ((math.pi / 2, 0, 0), (math.pi / 2, 0.5, 0.9), (0.45, 0, 0)):
        bpy.ops.mesh.primitive_torus_add(major_radius=size * 1.005, minor_radius=size * 0.035, major_segments=80, location=(x, y, z), rotation=tilt)
        add(bpy.context.object, gold)
    for side in (-1, 1):
        for row, (count, reach, lift, depth) in enumerate(((9, 4.6, 0.0, 0.05), (7, 3.1, 0.22, -0.02), (5, 1.8, 0.36, -0.08))):
            for k in range(count):
                t = k / (count - 1)
                ang = math.radians(44 - 58 * t)  # fan from raised primaries to low secondaries
                length = size * reach * (1.0 - 0.55 * t) / 2
                cx = x + side * (size * 0.8 + math.cos(ang) * length)
                cz = z + size * lift + math.sin(ang) * length
                ball((cx, y + depth + k * 0.006, cz), (length, size * 0.05, size * (0.17 - row * 0.02)), feather,
                     (0, -ang if side > 0 else math.pi + ang, 0), 3)


def emblem(size):
    """Ring, broom and winged orb, transparent background."""
    sc = scene(size, True)
    ring_gold = material("ring", (1.0, 0.68, 0.25), 1.0, 0.25, (1.0, 0.55, 0.12), 0.22)
    core = material("core", (1.0, 0.85, 0.5), 0.0, 0.4, (1.0, 0.76, 0.34), 1.25)
    for major, minor, mat, y in ((1.22, 0.105, ring_gold, 0.3), (1.22, 0.026, core, 0.17), (1.36, 0.018, ring_gold, 0.3),
                                 (1.07, 0.018, ring_gold, 0.3)):
        bpy.ops.mesh.primitive_torus_add(major_radius=major, minor_radius=minor, major_segments=160, minor_segments=20,
                                         location=(0, y, 0.05), rotation=(math.pi / 2, 0, 0))
        add(bpy.context.object, mat)
        bpy.ops.object.shade_smooth()
    for k in range(12):
        a = math.tau * k / 12
        bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=1, radius=0.05,
                                              location=(math.cos(a) * 1.22, 0.18, 0.05 + math.sin(a) * 1.22))
        add(bpy.context.object, ring_gold)
    orb(-0.42, -0.9, 0.56, 0.19, material("orb", (1.0, 0.7, 0.2), 1.0, 0.2, (1.0, 0.55, 0.1), 0.18),
        material("feather", (0.95, 0.85, 0.62), 0.6, 0.3, (1.0, 0.8, 0.5), 0.1))
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(ROOT, "assets", "broom_0.glb"))
    parts = [o for o in set(bpy.data.objects) - before]
    for o in parts:
        if o.type != "MESH":
            continue
        for i, m in enumerate(o.data.materials):
            key = m.name.split(".")[0]
            if key in LOOK:
                rgb, metal, rough, tex = LOOK[key]
                o.data.materials[i] = material(key + "_icon", rgb, metal, rough, image=tex)
    # the broom flies up and to the right: its long axis is Blender Y, turn it to face the camera
    turn = Matrix.Rotation(math.radians(-35), 4, "Y") @ Matrix.Scale(2.55, 4) @ Matrix.Rotation(math.radians(90), 4, "Z")
    for o in parts:
        if o.parent is None:
            o.matrix_world = turn @ o.matrix_world
    bpy.context.view_layer.update()
    pts = [o.matrix_world @ Vector(c) for o in parts if o.type == "MESH" for c in o.bound_box]
    centre = (Vector(map(min, zip(*pts))) + Vector(map(max, zip(*pts)))) / 2
    for o in parts:
        if o.parent is None:
            o.matrix_world = Matrix.Translation((-centre.x, -0.35 - centre.y, -centre.z + 0.03)) @ o.matrix_world
    return render(sc)


def castle(size):
    sc = scene(size, True)
    stone = material("stone", (0.012, 0.016, 0.038), 0.0, 0.9)
    lit = material("window", (1.0, 0.6, 0.2), 0.0, 0.5, (1.0, 0.55, 0.15), 3.0)

    def cyl(x, z0, z1, r, mat=stone, top=None):
        bpy.ops.mesh.primitive_cone_add(vertices=10, radius1=r, radius2=r if top is None else top, depth=z1 - z0,
                                        location=(x, 2, (z0 + z1) / 2))
        add(bpy.context.object, mat)

    def box(x, z, w, h, mat=stone, y=2.0):
        bpy.ops.mesh.primitive_cube_add(location=(x, y, z))
        o = bpy.context.object
        o.scale = (w / 2, 0.06, h / 2)
        add(o, mat)

    # crag
    verts = [(-2.3, 2, -2.2)] + [(x / 10, 2, -1.62 + 0.62 * math.exp(-((x / 10) / 1.15) ** 2) + random.uniform(-0.07, 0.07))
                                 for x in range(-21, 22, 2)] + [(2.3, 2, -2.2)]
    me = bpy.data.meshes.new("crag")
    me.from_pydata(verts, [], [list(range(len(verts)))])
    o = bpy.data.objects.new("crag", me)
    sc.collection.objects.link(o)
    add(o, stone)
    box(0, -0.98, 1.5, 0.34)
    box(0, -0.72, 0.95, 0.3)
    for k in range(17):  # battlements
        box(-0.72 + k * 0.09, -0.78, 0.045, 0.1)
    for k in range(10):
        box(-0.43 + k * 0.095, -0.54, 0.045, 0.09)
    for x, h, r in ((-0.93, 0.26, 0.055), (-0.58, 0.55, 0.045), (-0.25, 0.72, 0.05), (0.13, 0.86, 0.06), (0.48, 0.56, 0.045), (0.9, 0.3, 0.06)):
        cyl(x, -0.98, -0.98 + h, r)
        cyl(x, -0.98 + h, -0.98 + h + r * 5.0, r * 1.35, top=0.0)
    for x, h, r in ((-0.72, 0.42, 0.1), (-0.42, 0.78, 0.12), (-0.08, 1.05, 0.14), (0.3, 0.7, 0.11), (0.66, 0.5, 0.13)):
        base = -0.98
        cyl(x, base, base + h, r)
        cyl(x, base + h, base + h + r * 3.6, r * 1.35, top=0.0)
        for k in range(int(h / 0.22)):
            box(x + random.uniform(-r, r) * 0.4, base + 0.14 + k * 0.2, 0.028, 0.06, lit, 1.6)
    return render(sc)


def blur(a, radius):
    """Three box passes, a cheap gaussian."""
    for _ in range(3):
        for axis in (0, 1):
            pad = [(0, 0)] * a.ndim
            pad[axis] = (radius + 1, radius)
            c = np.cumsum(np.pad(a, pad, mode="edge"), axis=axis, dtype=np.float64)
            n = a.shape[axis]
            hi = np.take(c, range(2 * radius + 1, 2 * radius + 1 + n), axis=axis)
            lo = np.take(c, range(0, n), axis=axis)
            a = ((hi - lo) / (2 * radius + 1)).astype(np.float32)
    return a


def sky(size):
    y, x = np.mgrid[0:size, 0:size].astype(np.float32) / size
    top, mid, low = np.array([0.015, 0.03, 0.10]), np.array([0.07, 0.11, 0.27]), np.array([0.62, 0.32, 0.14])
    t = np.clip(y / 0.62, 0, 1)[..., None]
    u = np.clip((y - 0.55) / 0.4, 0, 1)[..., None] ** 1.3
    img = (top * (1 - t) + mid * t) * (1 - u) + low * u
    d = np.hypot(x - 0.5, y - 0.52)[..., None]
    img += np.exp(-(d / 0.27) ** 2) * np.array([0.33, 0.2, 0.08])
    rng = np.random.default_rng(3)
    stars = np.zeros((size, size), np.float32)
    for _ in range(170):
        sx, sy = rng.integers(2, size - 2), rng.integers(2, int(size * 0.55))
        stars[sy - 1:sy + 1, sx - 1:sx + 1] = rng.uniform(0.3, 0.9)
    img += blur(stars, max(1, size // 900))[..., None]
    img *= 1.0 - 0.45 * np.clip((np.hypot(x - 0.5, y - 0.5)[..., None] - 0.42) / 0.3, 0, 1)
    return img.astype(np.float32)


def motes(size, count, spread):
    rng = np.random.default_rng(9)
    y, x = np.mgrid[0:size, 0:size].astype(np.float32) / size
    out = np.zeros((size, size), np.float32)
    for _ in range(count):
        a, r = rng.uniform(0, math.tau), rng.uniform(*spread)
        cx, cy = 0.5 + math.cos(a) * r, 0.49 + math.sin(a) * r
        s = rng.uniform(0.0022, 0.0075)
        out += np.exp(-((x - cx) ** 2 + (y - cy) ** 2) / s ** 2) * rng.uniform(0.4, 1.0)
    return np.clip(out, 0, 1)


def over(base, layer):
    a = layer[..., 3:]
    return base * (1 - a) + layer[..., :3] * a


def glow(layer, size):
    bright = layer[..., :3] * layer[..., 3:] * np.clip(layer[..., :3].max(axis=2, keepdims=True) * 2.2 - 1.1, 0, 1)
    return blur(bright, size // 40) * 0.8 + blur(bright, size // 12) * 0.6


def save(name, rgb, alpha=None):
    n = rgb.shape[0]
    img = bpy.data.images.new(name, n, n, alpha=True)
    px = np.ones((n, n, 4), dtype=np.float32)
    px[..., :3] = np.clip(rgb, 0, 1)
    if alpha is not None:
        px[..., 3] = np.clip(alpha, 0, 1)
    img.pixels.foreach_set(px[::-1].ravel())
    img.filepath_raw = os.path.join(OUT, name + ".png")
    img.file_format = "PNG"
    img.save()


def compose(size, emblem_px, castle_px):
    back = over(sky(size), castle_px)
    g = glow(emblem_px, size)
    full = over(back + g, emblem_px) + g * 0.18
    full += motes(size, 46, (0.24, 0.47))[..., None] * np.array([1.0, 0.78, 0.42])
    return back, g, full


def shrink(a, k):
    """Area-average by a whole factor."""
    h, w = a.shape[0] // k, a.shape[1] // k
    return a[:h * k, :w * k].reshape(h, k, w, k, -1).mean(axis=(1, 3))


def external(path):
    img = bpy.data.images.load(path)
    img.scale(1152, 1152)
    px = np.empty(1152 * 1152 * 4, dtype=np.float32)
    img.pixels.foreach_get(px)
    return px.reshape(1152, 1152, 4)[::-1].copy()


def inset(layer, canvas, inner):
    k = layer.shape[0] // inner
    s = shrink(layer, k)[:inner, :inner]
    out = np.zeros((canvas, canvas, layer.shape[2]), np.float32)
    o = (canvas - s.shape[0]) // 2
    out[o:o + s.shape[0], o:o + s.shape[1]] = s
    return out


def main():
    custom = os.path.join(ROOT, "assets", "branding", "icon_custom.png")
    if os.path.exists(custom):  # externally designed artwork: square PNG, 1024 px or larger
        art = external(custom)
        big_emblem, big_castle, full = art, art, art[..., :3]
    else:
        big_emblem, big_castle = emblem(1152), castle(1152)
        full = compose(1152, big_emblem, big_castle)[2]
    save("icon_1024", full[64:-64, 64:-64])
    # legacy launcher icon with rounded corners
    small = shrink(full, 6)
    yy, xx = np.mgrid[0:192, 0:192] + 0.5
    corner = np.hypot(np.maximum(np.abs(xx - 96) - 56, 0), np.maximum(np.abs(yy - 96) - 56, 0))
    save("launcher_192", small, np.clip(40 - corner, 0, 1))
    # adaptive layers: 108 dp canvas, keep the emblem inside the 66 dp safe circle
    fg = inset(big_emblem, 432, 288)
    halo = blur(fg[..., :3] * fg[..., 3:] * np.clip(fg[..., :3].max(axis=2, keepdims=True) * 2.2 - 1.1, 0, 1), 9) * 1.5
    alpha = np.clip(fg[..., 3] + halo.max(axis=2) * (1 - fg[..., 3]), 0, 1)
    colour = (fg[..., :3] * fg[..., 3:] + halo) / np.maximum(alpha[..., None], 1e-3)
    save("adaptive_foreground", colour, alpha)
    save("adaptive_background", shrink(over(sky(1296), big_castle if os.path.exists(custom) and big_castle.shape[0] == 1296 else castle(1296)), 3))
    mono = inset(big_emblem, 432, 288)[..., 3]
    save("adaptive_monochrome", np.ones((432, 432, 3), np.float32), mono)
    print("ICON DONE")


if __name__ == "__main__":
    main()
