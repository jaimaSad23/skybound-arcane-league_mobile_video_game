"""Generates all game models. Run: blender --background --factory-startup --python tools/gen_assets.py
Models face -Y in Blender (+Z in Godot). One mesh per moving part, colour baked into vertex colours."""
import math
import os
import random

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets")
SRC = os.path.join(ROOT, "blender")
random.seed(11)


def lin(h):
    def f(c):
        return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
    return tuple(f(int(h[i:i + 2], 16) / 255) for i in (0, 2, 4)) + (1.0,)


GOLD, WOOD, WOOD_D, STRAW = lin("e8b83c"), lin("8a5a2e"), lin("5a3818"), lin("c9a455")
SKIN, LEATHER, DARK = lin("e3ab85"), lin("4a2f22"), lin("232028")
STONE, STONE_D, ROOF = lin("b9b0a2"), lin("8d8478"), lin("46518a")
GRASS, GRASS_L, LINE = lin("4f9a3c"), lin("5cab45"), lin("e9e6d8")


class Group:
    def __init__(self, name, pivot=(0, 0, 0)):
        self.name, self.pivot = name, Vector(pivot)
        self.verts, self.faces, self.colors = [], [], []

    def add(self, bm, color, loc=(0, 0, 0), rot=(0, 0, 0), scale=(1, 1, 1)):
        m = Matrix.LocRotScale(Vector(loc) - self.pivot, Euler(rot), Vector(scale))
        base = len(self.verts)
        bm.verts.ensure_lookup_table()
        bm.verts.index_update()
        self.verts += [m @ v.co for v in bm.verts]
        for f in bm.faces:
            self.faces.append([base + v.index for v in f.verts])
            self.colors.append(color)
        bm.free()

    def box(self, size, color, loc, rot=(0, 0, 0), bevel=0.0):
        bm = bmesh.new()
        bmesh.ops.create_cube(bm, size=1)
        bmesh.ops.scale(bm, vec=size, verts=bm.verts)
        if bevel:
            bmesh.ops.bevel(bm, geom=list(bm.edges), offset=bevel, segments=1, affect='EDGES', profile=0.5)
        self.add(bm, color, loc, rot)

    def cone(self, r1, r2, h, color, loc, rot=(0, 0, 0), seg=8, scale=(1, 1, 1)):
        bm = bmesh.new()
        bmesh.ops.create_cone(bm, cap_ends=True, segments=seg, radius1=r1, radius2=r2, depth=h)
        self.add(bm, color, loc, rot, scale)

    def ball(self, r, color, loc, sub=2, scale=(1, 1, 1)):
        bm = bmesh.new()
        bmesh.ops.create_icosphere(bm, subdivisions=sub, radius=r)
        self.add(bm, color, loc, scale=scale)

    def torus(self, R, r, color, loc, rot=(0, 0, 0), seg=28, tube=8):
        bm = bmesh.new()
        rings = []
        for i in range(seg):
            a = math.tau * i / seg
            ring = []
            for j in range(tube):
                b = math.tau * j / tube
                d = R + r * math.cos(b)
                ring.append(bm.verts.new((d * math.cos(a), d * math.sin(a), r * math.sin(b))))
            rings.append(ring)
        for i in range(seg):
            for j in range(tube):
                n, k = (i + 1) % seg, (j + 1) % tube
                bm.faces.new((rings[i][j], rings[n][j], rings[n][k], rings[i][k]))
        self.add(bm, color, loc, rot)

    def quad(self, points, color):
        bm = bmesh.new()
        bm.faces.new([bm.verts.new(p) for p in points])
        self.add(bm, color)

    def build(self, parent, mat):
        me = bpy.data.meshes.new(self.name)
        me.from_pydata(self.verts, [], self.faces)
        attr = me.color_attributes.new("Col", 'FLOAT_COLOR', 'CORNER')
        i = 0
        for poly, color in zip(me.polygons, self.colors):
            for _ in poly.loop_indices:
                attr.data[i].color = color
                i += 1
        me.color_attributes.active_color_index = 0
        me.materials.append(mat)
        ob = bpy.data.objects.new(self.name, me)
        ob.location = self.pivot
        ob.parent = parent
        bpy.context.collection.objects.link(ob)
        return ob


def export(name, groups):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    mat = bpy.data.materials.new("VertexColor")
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    attr = nodes.new("ShaderNodeVertexColor")
    attr.layer_name = "Col"
    mat.node_tree.links.new(attr.outputs["Color"], nodes["Principled BSDF"].inputs["Base Color"])
    root = bpy.data.objects.new(name, None)
    bpy.context.collection.objects.link(root)
    for g in groups:
        g.build(root, mat)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(SRC, name + ".blend"), compress=True)
    bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, name + ".glb"), export_format='GLB', export_yup=True)
    print("EXPORTED", name, sum(len(g.faces) for g in groups), "faces")


def rider(name, main, trim, accent):
    body, head = Group("Body"), Group("Head", (0, -0.05, 1.05))
    arm_l, arm_r = Group("ArmL", (0.36, -0.05, 0.92)), Group("ArmR", (-0.36, -0.05, 0.92))
    cape, broom = Group("Cape", (0, 0.16, 0.98)), Group("Broom")
    # tunic, belt, trim
    body.cone(0.33, 0.27, 0.66, main, (0, -0.01, 0.68), (0.12, 0, 0), 8, (1, 0.75, 1))
    body.box((0.56, 0.42, 0.1), LEATHER, (0, 0.01, 0.42), bevel=0.02)
    body.box((0.12, 0.05, 0.12), GOLD, (0, -0.21, 0.42))
    body.box((0.1, 0.04, 0.44), trim, (0, -0.24, 0.72), (0.12, 0, 0))
    for s in (1, -1):
        body.ball(0.14, accent, (0.33 * s, -0.04, 0.95), 1)
        body.cone(0.13, 0.11, 0.5, DARK, (0.2 * s, -0.19, 0.27), (math.radians(68), 0, 0))
        body.cone(0.1, 0.09, 0.42, DARK, (0.25 * s, -0.36, 0.0), (math.radians(-12), 0, 0))
        body.box((0.2, 0.36, 0.2), LEATHER, (0.26 * s, -0.37, -0.24), bevel=0.05)
    # head and helmet
    head.ball(0.23, SKIN, (0, -0.07, 1.27), 2)
    head.ball(0.265, main, (0, -0.04, 1.34), 2, (1, 1.05, 0.85))
    head.box((0.07, 0.46, 0.12), accent, (0, -0.02, 1.55), bevel=0.025)
    head.torus(0.25, 0.028, GOLD, (0, -0.05, 1.33), (0.15, 0, 0), 14, 5)
    for s in (1, -1):
        head.ball(0.034, DARK, (0.085 * s, -0.285, 1.28), 1)
    for g, s in ((arm_l, 1), (arm_r, -1)):
        g.cone(0.08, 0.11, 0.36, main, (0.41 * s, -0.11, 0.78), (math.radians(-30), math.radians(-12 * s), 0))
        g.cone(0.085, 0.075, 0.34, trim, (0.36 * s, -0.33, 0.58), (math.radians(-68), 0, math.radians(18 * s)))
        g.ball(0.11, LEATHER, (0.27 * s, -0.5, 0.48), 1)
    for i in range(3):
        w0, w1 = 0.26 + i * 0.07, 0.33 + i * 0.07
        y0, y1 = 0.17 + i * 0.22, 0.39 + i * 0.22
        z0, z1 = 0.98 - i * 0.17, 0.81 - i * 0.17
        col = accent if i == 2 else main
        cape.quad([(-w0, y0, z0), (w0, y0, z0), (w1, y1, z1), (-w1, y1, z1)], col)
        cape.quad([(-w1, y1, z1 - 0.012), (w1, y1, z1 - 0.012), (w0, y0, z0 - 0.012), (-w0, y0, z0 - 0.012)], trim)
    # broomstick
    flat = (math.pi / 2, 0, 0)
    broom.cone(0.075, 0.06, 2.3, WOOD, (0, -0.25, 0.05), flat)
    broom.cone(0.062, 0.03, 0.3, WOOD_D, (0, -1.53, 0.1), (math.radians(108), 0, 0))
    broom.ball(0.07, GOLD, (0, -1.68, 0.15), 1)
    for y in (0.82, 0.98):
        broom.torus(0.13, 0.03, GOLD if y < 0.9 else accent, (0, y, 0.05), flat, 10, 5)
    broom.cone(0.11, 0.3, 0.75, STRAW, (0, 1.28, 0.05), (-math.pi / 2, 0, 0), 9)
    for i in range(14):
        a = math.tau * i / 14
        broom.cone(0.035, 0.0, 0.55, WOOD if i % 2 else STRAW,
                   (math.cos(a) * 0.23, 1.78, 0.05 + math.sin(a) * 0.23),
                   (-math.pi / 2 + math.sin(a) * 0.18, 0, -math.cos(a) * 0.18), 4)
    export(name, [body, head, arm_l, arm_r, cape, broom])


def balls():
    g = Group("Ball")
    g.ball(0.55, lin("c4461f"), (0, 0, 0), 2)
    for rot in ((0, 0, 0), (math.pi / 2, 0, 0), (0, math.pi / 2, 0)):
        g.torus(0.55, 0.055, GOLD, (0, 0, 0), rot, 20, 5)
    export("ball", [g])
    g = Group("Hazard")
    g.ball(0.6, lin("5b1d8c"), (0, 0, 0), 2)
    for v in bmesh_dirs():
        g.cone(0.18, 0.0, 0.55, lin("c46bff"), v * 0.72, Vector((0, 0, 1)).rotation_difference(v).to_euler(), 5)
    export("hazard", [g])
    core = Group("Core")
    core.ball(0.42, lin("ffd23a"), (0, 0, 0), 2)
    core.torus(0.44, 0.04, lin("fff0a8"), (0, 0, 0), (math.pi / 2, 0, 0), 18, 5)
    wings = [Group("WingL", (0.3, 0, 0)), Group("WingR", (-0.3, 0, 0))]
    for g, s in zip(wings, (1, -1)):
        for i in range(3):
            pts = [(0.3 * s, -0.05 + i * 0.12, 0.05), ((1.5 - i * 0.25) * s, 0.15 + i * 0.3, 0.45 - i * 0.22),
                   (0.45 * s, 0.14 + i * 0.12, -0.02)]
            g.quad(pts, lin("fff3c4"))
            g.quad([(p[0], p[1], p[2] - 0.01) for p in reversed(pts)], lin("f4d67a"))
    export("wisp", [core] + wings)


def bmesh_dirs():
    out = []
    for x, y, z in ((1, 0, 0), (-1, 0, 0), (0, 1, 0), (0, -1, 0), (0, 0, 1), (0, 0, -1),
                    (1, 1, 1), (-1, -1, 1), (1, -1, -1), (-1, 1, -1)):
        out.append(Vector((x, y, z)).normalized())
    return out


def hoop():
    ring, pole = Group("Ring"), Group("Pole", (0, 0, -2.6))
    ring.torus(2.6, 0.27, GOLD, (0, 0, 0), (0, math.pi / 2, 0), 32, 8)
    ring.torus(2.95, 0.07, lin("fbe29a"), (0, 0, 0), (0, math.pi / 2, 0), 32, 5)
    ring.cone(0.45, 0.25, 0.5, GOLD, (0, 0, -2.75))
    # unit-height pole below the ring; the game scales it to reach the ground
    pole.cone(0.22, 0.16, 1.0, lin("b8892c"), (0, 0, -3.1), seg=8)
    export("hoop", [ring, pole])


def stadium():
    ground, field, stone = Group("Ground"), Group("Field"), Group("Stone")
    crowd, flags, scenery = Group("Crowd"), Group("Flags"), Group("Scenery")
    red, blue = lin("b01f2a"), lin("2a66c8")
    ground.cone(420, 420, 0.4, lin("47773a"), (0, 0, -0.45), seg=48)
    for i in range(14):
        field.box((7.6, 64, 0.1), GRASS if i % 2 else GRASS_L, (-49.4 + i * 7.6, 0, -0.1))
    field.box((0.4, 64, 0.06), LINE, (0, 0, 0))
    field.torus(9, 0.2, LINE, (0, 0, 0), seg=48, tube=4)
    for s, col in ((-1, red), (1, blue)):
        field.torus(14, 0.25, col, (42 * s, 0, 0), seg=48, tube=4)
    # perimeter walls with merlons
    for y in (-33.5, 33.5):
        stone.box((108, 1.6, 4), STONE, (0, y, 2), bevel=0.15)
        for i in range(27):
            stone.box((2, 1.8, 1), STONE_D, (-52 + i * 4, y, 4.5), bevel=0.1)
    for x in (-54, 54):
        side = red if x < 0 else blue
        stone.box((1.6, 68, 4), STONE, (x, 0, 2), bevel=0.15)
        for i in range(17):
            stone.box((1.8, 2, 1), STONE_D, (x, -32 + i * 4, 4.5), bevel=0.1)
        # arcade behind each goal
        ax = x * 1.13
        for i in range(-3, 4):
            stone.box((2.4, 2.4, 11), STONE, (ax, i * 9, 5.5), bevel=0.3)
        for i in range(-3, 3):
            for k in range(7):  # half-round arch between the pillars
                a = math.pi * (k + 0.5) / 7
                stone.box((1.8, 1.9, 1.1), STONE_D, (ax, i * 9 + 4.5 + math.cos(a) * 3.6, 9.2 + math.sin(a) * 3.6),
                          (a - math.pi / 2, 0, 0), bevel=0.1)
        stone.box((3, 58, 1.4), STONE, (ax, 0, 14), bevel=0.2)
        for y in (-18, 0, 18):
            flags.box((0.15, 3.4, 6), side, (x - math.copysign(0.9, x), y, 4.2))
            flags.cone(0.9, 0.9, 0.2, GOLD, (x - math.copysign(1.0, x), y, 4.8), (0, math.pi / 2, 0), 6)
    # terraced stands on the long sides
    palette = [red, blue, lin("e8d9b0"), lin("3f7d4e"), lin("7a4b8c"), lin("d98b2b")]
    for s in (-1, 1):
        for tier in range(4):
            y = s * (37 + tier * 3.4)
            stone.box((84, 3.4, 2.4 + tier * 2.2), STONE if tier % 2 else STONE_D, (0, y, (2.4 + tier * 2.2) / 2), bevel=0.15)
            top = 2.4 + tier * 2.2
            x = -40.5
            while x < 40:
                c = red if x < -14 else blue if x > 14 else random.choice(palette)
                if random.random() < 0.25:
                    c = random.choice(palette)
                crowd.box((0.8, 0.6, 1.1), c, (x, y, top + 0.55))
                crowd.box((0.55, 0.55, 0.5), SKIN, (x, y, top + 1.35))
                x += random.uniform(1.4, 2.2)
        for x in (-42, -14, 14, 42):
            stone.cone(0.35, 0.35, 16, WOOD_D, (x, s * 50.5, 8), seg=6)
        for x0, col in ((-28, red), (0, GOLD), (28, blue)):
            flags.box((28.5, 8, 0.4), col, (x0, s * 48, 15.6), (math.radians(-12 * s), 0, 0))
    # towers
    for x in (-62, -28, 28, 62):
        for y in (-52, 52):
            col = red if x < 0 else blue
            h = 24 if abs(x) > 40 else 20
            stone.cone(4.2, 3.6, h, STONE, (x, y, h / 2), seg=10)
            stone.cone(4.4, 4.4, 1.6, STONE_D, (x, y, h + 0.6), seg=10)
            stone.cone(4.8, 0.0, 8, ROOF, (x, y, h + 5.4), seg=10)
            for k in range(3):
                stone.box((0.9, 8.0, 1.6), DARK, (x, y, 6 + k * 5.5))
            flags.cone(0.15, 0.15, 5, WOOD_D, (x, y, h + 11), seg=5)
            flags.box((3.6, 0.12, 2), col, (x + 1.9, y, h + 12.4))
    # mountains, trees, clouds
    for i in range(26):
        a = math.tau * i / 26 + random.uniform(-0.1, 0.1)
        d = random.uniform(260, 340)
        h, r = random.uniform(55, 120), random.uniform(50, 85)
        p = (math.cos(a) * d, math.sin(a) * d)
        scenery.cone(r, 0, h, random.choice([lin("6d7488"), lin("7b7f8e"), lin("5f6b74")]), (p[0], p[1], h / 2), seg=7)
        scenery.cone(r * 0.3, 0, h * 0.3, lin("eef2fa"), (p[0], p[1], h * 0.853), seg=7)
    for _ in range(170):
        a, d = random.uniform(0, math.tau), random.uniform(95, 210)
        x, y, k = math.cos(a) * d, math.sin(a) * d, random.uniform(0.8, 1.8)
        scenery.cone(0.5 * k, 0.4 * k, 2 * k, WOOD_D, (x, y, k), seg=5)
        scenery.cone(2.6 * k, 0, 6 * k, random.choice([lin("2f6b3a"), lin("3a7d3f"), lin("285c38")]), (x, y, 5 * k), seg=7)
    for _ in range(14):
        x, y, z = random.uniform(-250, 250), random.uniform(-250, 250), random.uniform(95, 140)
        for j in range(4):
            scenery.ball(random.uniform(6, 11), lin("fbf1e6"), (x + j * 9, y + random.uniform(-4, 4), z), 1, (1.3, 1, 0.55))
    export("stadium", [ground, field, stone, crowd, flags, scenery])


os.makedirs(OUT, exist_ok=True)
os.makedirs(SRC, exist_ok=True)
open(os.path.join(SRC, ".gdignore"), "a").close()
rider("rider_crimson", lin("b3202c"), lin("f0a02e"), GOLD)
rider("rider_frost", lin("2560c4"), lin("d8ecf8"), lin("7fe3f0"))
balls()
hoop()
stadium()
print("ASSETS DONE")
