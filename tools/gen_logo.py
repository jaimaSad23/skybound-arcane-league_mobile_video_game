"""Title logo: winged crest, engraved antique-gold lettering, broomstick divider and scrollwork. Transparent PNG.
Usage: blender --background --factory-startup --python tools/gen_logo.py
An externally designed assets/branding/logo_custom.png is used by the game instead, when present."""
import math
import os
import sys

import bpy
import numpy as np
from mathutils import Matrix, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import gen_icon as I  # noqa: E402

OUT = os.path.join(I.ROOT, "assets", "branding")
os.makedirs(OUT, exist_ok=True)
W, H, UNIT = 1600, 1000, 200  # pixels, and pixels per Blender unit


def link(name, data, mat):
    ob = bpy.data.objects.new(name, data)
    bpy.context.scene.collection.objects.link(ob)
    data.materials.append(mat)
    return ob


def metal(name, deep, bright, rough, scale=7.0, marks=0.18):
    """Weathered metal: mottled between two tones, with fine hammer marks."""
    m = I.material(name, bright, 1.0, rough)
    nodes, links = m.node_tree.nodes, m.node_tree.links
    b = nodes["Principled BSDF"]
    coord = nodes.new("ShaderNodeTexCoord")
    patina = nodes.new("ShaderNodeTexNoise")
    patina.inputs["Scale"].default_value = scale
    patina.inputs["Detail"].default_value = 8.0
    ramp = nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].position, ramp.color_ramp.elements[0].color = 0.36, deep + (1,)
    ramp.color_ramp.elements[1].position, ramp.color_ramp.elements[1].color = 0.62, bright + (1,)
    grain = nodes.new("ShaderNodeTexNoise")
    grain.inputs["Scale"].default_value = 45.0
    bump = nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = marks
    bump.inputs["Distance"].default_value = 0.03
    links.new(coord.outputs["Object"], patina.inputs["Vector"])
    links.new(coord.outputs["Object"], grain.inputs["Vector"])
    links.new(patina.outputs["Fac"], ramp.inputs["Fac"])
    links.new(ramp.outputs["Color"], b.inputs["Base Color"])
    links.new(grain.outputs["Fac"], bump.inputs["Height"])
    links.new(bump.outputs["Normal"], b.inputs["Normal"])
    return m


def studio():
    """A gradient sky for the metal to reflect: dark floor, amber horizon, pale zenith."""
    sc = I.scene(W, True)
    sc.render.resolution_x, sc.render.resolution_y = W, H
    sc.camera.data.ortho_scale = W / UNIT
    sc.cycles.samples = 96
    nodes, links = sc.world.node_tree.nodes, sc.world.node_tree.links
    coord = nodes.new("ShaderNodeTexCoord")
    split = nodes.new("ShaderNodeSeparateXYZ")
    half = nodes.new("ShaderNodeMapRange")
    half.inputs["From Min"].default_value = -1.0
    ramp = nodes.new("ShaderNodeValToRGB")
    els = ramp.color_ramp.elements
    els[0].position, els[0].color = 0.25, (0.02, 0.012, 0.01, 1)
    els[1].position, els[1].color = 0.95, (0.95, 0.9, 0.82, 1)
    for pos, col in ((0.46, (0.5, 0.24, 0.07, 1)), (0.54, (1.0, 0.72, 0.36, 1)), (0.66, (0.09, 0.07, 0.1, 1))):
        els.new(pos).color = col
    links.new(coord.outputs["Generated"], split.inputs[0])
    links.new(split.outputs["Z"], half.inputs["Value"])
    links.new(half.outputs["Result"], ramp.inputs["Fac"])
    links.new(ramp.outputs["Color"], nodes["Background"].inputs[0])
    nodes["Background"].inputs[1].default_value = 0.9
    return sc


def tube(points, radius, mat, y=0.0, closed=False, taper=None):
    """Round metal wire through (x, z) points; taper(t) scales its thickness along the way."""
    curve = bpy.data.curves.new("wire", "CURVE")
    curve.dimensions, curve.bevel_depth, curve.bevel_resolution, curve.use_fill_caps = "3D", radius, 4, True
    spline = curve.splines.new("POLY")
    spline.points.add(len(points) - 1)
    for k, (p, (x, z)) in enumerate(zip(spline.points, points)):
        p.co = (x, y, z, 1)
        p.radius = taper(k / (len(points) - 1)) if taper else 1.0
    spline.use_cyclic_u = closed
    return link("wire", curve, mat)


def plate(outline, mat, y, thickness, bevel):
    """A flat (x, z) outline given some depth and a rounded edge."""
    n = len(outline)
    verts = [(x, y - thickness / 2, z) for x, z in outline] + [(x, y + thickness / 2, z) for x, z in outline]
    faces = [list(range(n)), list(range(2 * n - 1, n - 1, -1))]
    faces += [[(k + 1) % n, k, k + n, (k + 1) % n + n] for k in range(n)]
    me = bpy.data.meshes.new("plate")
    me.from_pydata(verts, [], faces)
    ob = link("plate", me, mat)
    mod = ob.modifiers.new("edge", "BEVEL")
    mod.width, mod.segments, mod.limit_method = bevel, 3, "ANGLE"
    return ob


def bead(x, z, r, mat, y=0.0):
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=4, radius=r, location=(x, y, z))
    I.add(bpy.context.object, mat)
    bpy.ops.object.shade_smooth()


def feather(side, root, angle, length, width, mat, y):
    """One sculpted feather: a cambered blade with a raised quill."""
    ux, uz = math.cos(angle), math.sin(angle)

    def at(t, off):
        v = off + 0.11 * length * t * t  # tips sweep upward
        return side * (root[0] + ux * length * t - uz * v), root[1] + uz * length * t + ux * v

    steps = [k / 18 for k in range(19)]
    half = [width * math.sin(math.pi * min(0.04 + 0.93 * t, 1.0)) ** 0.55 * (1.0 - 0.35 * t) for t in steps]
    outline = [at(t, h) for t, h in zip(steps, half)] + [at(t, -h) for t, h in zip(steps[::-1], half[::-1])]
    if side < 0:
        outline.reverse()
    plate(outline, mat, y, 0.05, 0.016)
    tube([at(t, 0.0) for t in steps[:-2]], 0.012, mat, y - 0.035, taper=lambda t: 1.0 - 0.8 * t)


def wings(gold, pale):
    for side in (-1, 1):
        for row, (count, reach, drop, mat, y) in enumerate(((10, 1.0, 0.0, gold, 0.34), (9, 0.62, -0.03, pale, 0.26),
                                                            (8, 0.34, -0.05, gold, 0.18))):
            for k in range(count):
                t = k / (count - 1)
                root = (0.55 + 1.22 * t, 1.30 + 0.40 * math.sin(t * math.pi * 0.62) - drop)
                angle = math.radians(-58 + 80 * t ** 1.15)
                length = (0.50 + 0.85 * t ** 1.3) * reach + 0.08
                feather(side, root, angle, length, 0.085 - 0.012 * row, mat, y + 0.004 * k)
        arm = [(side * (0.5 + 1.34 * t), 1.34 + 0.40 * math.sin(t * math.pi * 0.62)) for t in (k / 30 for k in range(31))]
        tube(arm, 0.055, gold, 0.12, taper=lambda t: 1.0 - 0.75 * t)


def shield_outline(s):
    """Heater shield with a peaked top, centred on z = 1.32."""
    right = [(0.0, 0.86), (0.28, 0.76), (0.5, 0.8), (0.68, 0.72), (0.68, 0.2), (0.64, -0.14), (0.52, -0.46), (0.3, -0.72), (0.0, -0.94)]
    pts = right + [(-x, z) for x, z in right[-2:0:-1]]
    return [(x * s, 1.32 + z * s) for x, z in pts]


def crest(gold, pale, enamel):
    plate(shield_outline(1.0), enamel, 0.0, 0.14, 0.04)
    tube(shield_outline(1.0), 0.052, gold, -0.08, closed=True)
    tube(shield_outline(0.87), 0.014, pale, -0.09, closed=True)
    for x, top, r in ((-0.33, 1.20, 0.13), (0.0, 1.42, 0.16), (0.33, 1.20, 0.13)):  # the three goal hoops
        tube([(x + r * math.cos(a), top + r * math.sin(a)) for a in (math.tau * k / 40 for k in range(40))], 0.028, gold, -0.14, closed=True)
        foot = 0.66 if x == 0.0 else 0.80
        tube([(x, top - r), (x, foot)], 0.022, gold, -0.14)
        bead(x, foot, 0.038, gold, -0.14)
    I.orb(0, -0.2, 1.84, 0.13, pale, pale)
    # finial: a four-point star above the peak
    star = []
    for k in range(8):
        a, r = math.tau * k / 8, (0.2 if k % 4 == 2 else 0.14) if k % 2 == 0 else 0.035
        star.append((r * math.cos(a), 2.27 + r * math.sin(a)))
    plate(star, pale, -0.05, 0.08, 0.012)


def scroll(x0, z0, x1, curl, turns, mat, side, radius=0.024):
    """A stem running outward from (x0, z0) that ends in a spiral."""
    pts = [(x0 + (x1 - x0) * t, z0 + 0.05 * curl * math.sin(t * math.pi)) for t in (k / 24 for k in range(25))]
    size, centre = 0.13, (x1, z0 + 0.13 * curl)
    for k in range(1, 61):
        t = k / 60
        a = -math.pi / 2 * curl + curl * math.tau * turns * t
        r = size * (1.0 - 0.72 * t)
        pts.append((centre[0] + r * math.cos(a), centre[1] + r * math.sin(a)))
    tube([(side * x, z) for x, z in pts], radius, mat, taper=lambda t: 0.3 + 0.7 * math.sin(math.pi * (0.08 + 0.84 * t)))
    bead(side * pts[-1][0], pts[-1][1], radius * 1.2, mat)


def broom(z, length):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(I.ROOT, "assets", "broom_0.glb"))
    parts = [o for o in set(bpy.data.objects) - before]
    for o in parts:
        if o.type == "MESH":
            for i, m in enumerate(o.data.materials):
                key = m.name.split(".")[0]
                if key in I.LOOK:
                    rgb, met, rough, tex = I.LOOK[key]
                    o.data.materials[i] = I.material(key + "_logo", rgb, met, rough, image=tex)

    def bounds():
        bpy.context.view_layer.update()
        pts = [o.matrix_world @ Vector(c) for o in parts if o.type == "MESH" for c in o.bound_box]
        return Vector(map(min, zip(*pts))), Vector(map(max, zip(*pts)))

    def move(matrix):
        for o in parts:
            if o.parent is None:
                o.matrix_world = matrix @ o.matrix_world

    move(Matrix.Rotation(math.radians(90), 4, "Z"))  # long axis across the picture
    lo, hi = bounds()
    k = length / (hi.x - lo.x)
    move(Matrix.Diagonal((k, k, k * 0.52, 1.0)))  # slimmed: a divider, not a second title
    lo, hi = bounds()
    centre = (lo + hi) / 2
    move(Matrix.Translation((-centre.x, -centre.y, z - centre.z)))


def text(body, z, size, width, mat, spacing, depth):
    curve = bpy.data.curves.new(body, "FONT")
    curve.body = body
    curve.font = bpy.data.fonts.load(os.path.join(I.ROOT, "assets", "cinzel_decorative.ttf"), check_existing=True)
    curve.size, curve.align_x, curve.align_y = size, "CENTER", "CENTER"
    curve.space_character = spacing
    curve.extrude, curve.bevel_depth, curve.bevel_resolution = depth, size * 0.016, 4
    curve.offset = 0.0  # an offset splits the joints of this font
    ob = link(body, curve, mat)
    ob.location, ob.rotation_euler = (0, -0.3, z), (math.pi / 2, 0, 0)
    bpy.context.view_layer.update()
    ob.scale = (width / ob.dimensions.x,) * 3
    return ob


def render(sc, name):
    path = os.path.join(I.TEMP, name + ".png")
    sc.render.filepath = path
    bpy.ops.render.render(write_still=True)
    img = bpy.data.images.load(path, check_existing=False)
    px = np.empty(W * H * 4, dtype=np.float32)
    img.pixels.foreach_get(px)
    return px.reshape(H, W, 4)[::-1].copy()


def erode(mask, n):
    for k in range(n):
        near = np.minimum(np.roll(mask, 1, 0), np.roll(mask, -1, 0))
        near = np.minimum(near, np.minimum(np.roll(mask, 1, 1), np.roll(mask, -1, 1)))
        mask = np.minimum(mask, near)
    return mask


def engrave(layer, inset, groove, rows):
    """Chases a line just inside each letter and warms the metal from crown to foot."""
    rgb, a = layer[..., :3].copy(), layer[..., 3]
    solid = (a > 0.5).astype(np.float32)
    cut = erode(solid, inset) - erode(solid, inset + groove)
    cut = I.blur(cut, 1)
    lip = np.clip(np.roll(cut, 2, 0) - cut, 0, 1)
    top, bottom = rows
    t = np.clip((np.arange(H, dtype=np.float32) - top) / (bottom - top), 0, 1)[:, None, None]
    crown, foot = np.array([1.08, 1.04, 0.94], np.float32), np.array([0.92, 0.7, 0.45], np.float32)
    rgb *= crown * (1 - t) + foot * t
    rgb *= 1.0 - 0.68 * np.clip(cut * 1.3, 0, 1)[..., None]
    rgb += lip[..., None] * np.array([0.45, 0.34, 0.16], np.float32)
    return np.dstack([np.clip(rgb, 0, 1), a])


def under(top, rgb, alpha):
    """Composites straight-alpha `top` over a flat colour with its own alpha."""
    a = top[..., 3]
    out = a + alpha * (1 - a)
    colour = (top[..., :3] * a[..., None] + np.asarray(rgb, np.float32) * (alpha * (1 - a))[..., None]) / np.maximum(out, 1e-4)[..., None]
    return np.dstack([colour, out]).astype(np.float32)


def rows_of(layer):
    used = np.where((layer[..., 3] > 0.5).any(axis=1))[0]
    return used[0], used[-1]


def main():
    sc = studio()
    gold = metal("gold", (0.36, 0.19, 0.045), (0.95, 0.66, 0.24), 0.27)
    pale = metal("pale", (0.66, 0.45, 0.17), (1.0, 0.83, 0.47), 0.24)
    enamel = I.material("enamel", (0.002, 0.008, 0.05), 0.0, 0.5, (0.008, 0.025, 0.14), 0.35)
    enamel.node_tree.nodes["Principled BSDF"].inputs["Specular IOR Level"].default_value = 0.15
    letter = metal("letter", (0.62, 0.39, 0.12), (1.0, 0.82, 0.44), 0.22, 3.5, 0.05)
    wings(gold, pale)
    crest(gold, pale, enamel)
    broom(-1.14, 6.2)
    for side in (-1, 1):
        scroll(2.18, -1.73, 3.22, 1, 1.35, gold, side)
        scroll(2.18, -1.73, 2.78, -1, 1.2, gold, side, 0.018)
        bead(side * 2.05, -1.73, 0.055, pale)
        bead(side * 1.95, -1.73, 0.028, gold)
    tube([(-0.55, -2.11), (0.0, -2.18), (0.55, -2.11)], 0.016, gold)
    bead(0.0, -2.18, 0.05, pale)
    art = [o for o in sc.collection.objects if o.type in ("MESH", "CURVE", "FONT", "EMPTY")]
    ornament = render(sc, "ornament")

    for o in art:
        o.hide_render = True
    title = text("SKYBOUND", -0.27, 1.4, 6.9, letter, 1.0, 0.09)
    word = render(sc, "title")
    title.hide_render = True
    text("ARCANE LEAGUE", -1.73, 0.46, 3.7, letter, 1.16, 0.04)
    sub = render(sc, "subtitle")

    letters = engrave(word, 6, 4, rows_of(word))
    letters[..., :3] = np.clip(letters[..., :3] * 1.2, 0, 1)
    small = engrave(sub, 2, 2, rows_of(sub))
    small[..., :3] = np.clip(small[..., :3] * 1.45, 0, 1)  # thin strokes need the extra light
    for layer in (letters, small):  # crisp dark keyline so the words hold up on a bright sky
        ring = np.clip(I.blur(layer[..., 3], 3) * 3.2, 0, 1)
        layer[:] = under(layer, (0.085, 0.045, 0.015), ring * 0.96)
    out = ornament
    for layer in (letters, small):
        a = layer[..., 3:]
        total = a + out[..., 3:] * (1 - a)
        out = np.dstack([(layer[..., :3] * a + out[..., :3] * out[..., 3:] * (1 - a)) / np.maximum(total, 1e-4), total])
    shadow = np.clip(I.blur(np.roll(out[..., 3], 10, 0), 9) * 0.9, 0, 1)
    out = under(out, (0.015, 0.012, 0.03), shadow * 0.7)
    y, x = np.mgrid[0:H, 0:W].astype(np.float32)
    halo = np.exp(-(((x - W / 2) / 430) ** 2 + ((y - 240) / 220) ** 2)) * 0.34
    fade = np.clip(np.minimum.reduce([x, W - 1 - x, y, H - 1 - y]) / 60.0, 0, 1)
    out = under(out, (1.0, 0.62, 0.2), halo * fade)

    img = bpy.data.images.new("logo", W, H, alpha=True)
    img.pixels.foreach_set(np.clip(out, 0, 1)[::-1].astype(np.float32).ravel())
    img.filepath_raw = os.path.join(OUT, "logo.png")
    img.file_format = "PNG"
    img.save()
    print("LOGO DONE")


main()
