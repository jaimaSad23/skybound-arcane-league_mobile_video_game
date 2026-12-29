"""Generates all game models. Run: blender --background --factory-startup --python tools/gen_assets.py
Models face -Y in Blender (+Z in Godot). Material *names* are replaced by PBR materials in scripts/materials.gd."""
import json
import math
import os
import random

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector, noise

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets")
SRC = os.path.join(ROOT, "blender")
V = Vector
random.seed(11)

# viewport colours only (also used for the sprite renders)
COLORS = {
    "team": (0.35, 0.02, 0.03), "cloth": (0.035, 0.03, 0.035), "leather": (0.12, 0.055, 0.025),
    "leather_dark": (0.04, 0.02, 0.012), "skin": (0.55, 0.3, 0.2), "hair": (0.05, 0.025, 0.012),
    "eye": (0.01, 0.01, 0.01), "gold": (0.6, 0.38, 0.08), "steel": (0.28, 0.29, 0.31),
    "wood": (0.13, 0.065, 0.025), "bristle": (0.3, 0.18, 0.06), "stone": (0.3, 0.27, 0.23),
    "stone_dark": (0.16, 0.14, 0.13), "roof": (0.05, 0.07, 0.12), "planks": (0.16, 0.09, 0.045),
    "dark": (0.008, 0.008, 0.01), "banner_red": (0.3, 0.015, 0.02), "banner_blue": (0.015, 0.06, 0.27), "sash_red": (0.8, 0.6, 0.2), "sash_blue": (0.7, 0.7, 0.75),
    "grass": (0.07, 0.13, 0.025), "rock": (0.18, 0.16, 0.14), "snow": (0.75, 0.78, 0.85),
    "needle": (0.015, 0.06, 0.025), "terrain": (0.1, 0.12, 0.05), "iron": (0.05, 0.05, 0.06), "glow_purple": (0.5, 0.1, 1.0),
    "glow_gold": (1.0, 0.65, 0.12), "feather": (1.0, 0.85, 0.5), "ball": (0.22, 0.05, 0.015),
}


def material(name):
    m = bpy.data.materials.get(name)
    if m is None:
        m = bpy.data.materials.new(name)
        m.use_nodes = True
        bsdf = m.node_tree.nodes["Principled BSDF"]
        bsdf.inputs["Base Color"].default_value = COLORS[name] + (1.0,)
        bsdf.inputs["Roughness"].default_value = 0.8
    return m


class Group:
    def __init__(self, name, pivot=(0, 0, 0), parent=None):
        self.name, self.pivot, self.parent = name, V(pivot), parent
        self.verts, self.faces, self.mats, self.smooth = [], [], [], []
        self.obj = None

    def mesh(self, verts, faces, mat, smooth=True):
        used = sorted({i for f in faces for i in f})
        remap = {old: new for new, old in enumerate(used)}
        verts, faces = [verts[i] for i in used], [[remap[i] for i in f] for f in faces]
        base = len(self.verts)
        self.verts += [V(v) - self.pivot for v in verts]
        for f in faces:
            self.faces.append([base + i for i in f])
            self.mats.append(mat)
            self.smooth.append(smooth)

    def loft(self, path, radii, mat, seg=12, sub=3, cap=True, up=(0, 0, 1)):
        """Smooth tube through `path`; radii are (side, depth) pairs. Catmull-Rom interpolated."""
        pts, rad = [], []
        n = len(path)
        P = [V(p) for p in path]
        R = [V((r, r)) if isinstance(r, (int, float)) else V(r) for r in radii]
        for i in range(n - 1):
            p0, p1, p2, p3 = P[max(i - 1, 0)], P[i], P[i + 1], P[min(i + 2, n - 1)]
            for s in range(sub):
                t = s / sub
                pts.append(0.5 * ((2 * p1) + (p2 - p0) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t
                                  + (3 * p1 - p0 - 3 * p2 + p3) * t * t * t))
                rad.append(R[i].lerp(R[i + 1], t))
        pts.append(P[-1])
        rad.append(R[-1])
        verts, faces = [], []
        side = None
        for i, p in enumerate(pts):
            tan = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
            if side is None:
                ref = V(up) if abs(tan.dot(V(up))) < 0.95 else V((0, 1, 0))
                side = tan.cross(ref).normalized()
            else:
                side = (side - tan * side.dot(tan)).normalized()
            other = side.cross(tan)
            for k in range(seg):
                a = math.tau * k / seg
                verts.append(p + side * math.cos(a) * rad[i].x + other * math.sin(a) * rad[i].y)
        for i in range(len(pts) - 1):
            for k in range(seg):
                a, b = i * seg + k, i * seg + (k + 1) % seg
                faces.append((a, b, b + seg, a + seg))
        if cap:
            faces.append(tuple(range(seg - 1, -1, -1)))
            faces.append(tuple((len(pts) - 1) * seg + k for k in range(seg)))
        self.mesh(verts, faces, mat)

    def ellipsoid(self, c, r, mat, seg=16, rings=10, deform=None, keep=None, rot=(0, 0, 0)):
        verts, faces = [], []
        m = Euler(rot).to_matrix()
        for i in range(rings + 1):
            th = math.pi * i / rings
            for k in range(seg):
                ph = math.tau * k / seg
                d = V((math.sin(th) * math.cos(ph), math.sin(th) * math.sin(ph), math.cos(th)))
                p = V((d.x * r[0], d.y * r[1], d.z * r[2]))
                if deform:
                    p = deform(p, d)
                verts.append(V(c) + m @ p)
        for i in range(rings):
            for k in range(seg):
                a, b = i * seg + k, i * seg + (k + 1) % seg
                if keep and not keep(sum((verts[j] for j in (a, b, b + seg, a + seg)), V()) / 4 - V(c)):
                    continue
                faces.append((a, a + seg, b + seg, b))
        self.mesh(verts, faces, mat)

    def box(self, size, mat, loc, rot=(0, 0, 0), bevel=0.0):
        bm = bmesh.new()
        bmesh.ops.create_cube(bm, size=1)
        bmesh.ops.scale(bm, vec=size, verts=bm.verts)
        if bevel:
            bmesh.ops.bevel(bm, geom=list(bm.edges), offset=bevel, segments=1, affect='EDGES', profile=0.5)
        bm.verts.index_update()
        m = Matrix.LocRotScale(V(loc), Euler(rot), None)
        self.mesh([m @ v.co for v in bm.verts], [[v.index for v in f.verts] for f in bm.faces], mat, False)
        bm.free()

    def sheet(self, fn, nu, nv, mat, both=True):
        """Parametric cloth surface fn(u, v) -> point, u and v in 0..1."""
        verts = [V(fn(i / nu, j / nv)) for j in range(nv + 1) for i in range(nu + 1)]
        faces = []
        for j in range(nv):
            for i in range(nu):
                a = j * (nu + 1) + i
                faces.append((a, a + 1, a + nu + 2, a + nu + 1))
        self.mesh(verts, faces, mat)
        if both:
            off = [v + V((0, 0.004, -0.004)) for v in verts]
            self.mesh(off, [f[::-1] for f in faces], mat)

    def torus(self, R, r, mat, loc, rot=(0, 0, 0), seg=28, tube=8):
        m = Matrix.LocRotScale(V(loc), Euler(rot), None)
        verts, faces = [], []
        for i in range(seg):
            a = math.tau * i / seg
            for j in range(tube):
                b = math.tau * j / tube
                d = R + r * math.cos(b)
                verts.append(m @ V((d * math.cos(a), d * math.sin(a), r * math.sin(b))))
        for i in range(seg):
            for j in range(tube):
                n, k = (i + 1) % seg, (j + 1) % tube
                faces.append((i * tube + j, n * tube + j, n * tube + k, i * tube + k))
        self.mesh(verts, faces, mat)

    def build(self, root):
        me = bpy.data.meshes.new(self.name)
        me.from_pydata(self.verts, [], self.faces)
        names = sorted(set(self.mats))
        for n in names:
            me.materials.append(material(n))
        for poly, mat, smooth in zip(me.polygons, self.mats, self.smooth):
            poly.material_index = names.index(mat)
            poly.use_smooth = smooth
        ob = bpy.data.objects.new(self.name, me)
        ob.parent = self.parent.obj if self.parent else root
        ob.location = self.pivot - (self.parent.pivot if self.parent else V())
        bpy.context.collection.objects.link(ob)
        self.obj = ob


def scene(name, groups):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    root = bpy.data.objects.new(name, None)
    bpy.context.collection.objects.link(root)
    for g in groups:
        g.build(root)


def export(name, groups):
    scene(name, groups)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(SRC, name + ".blend"), compress=True)
    bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, name + ".glb"), export_format='GLB', export_yup=True)
    print("EXPORTED", name, sum(len(g.faces) for g in groups), "faces")


# ------------------------------------------------------------------ balls

def balls():
    """Real sizes: Quaffle 30.5 cm, Bludger 25.4 cm, Snitch body 4.5 cm."""
    g = Group("Ball")
    r = 0.1525
    g.ellipsoid((0, 0, 0), (r, r, r), "ball", 32, 20)
    for rot in ((0, 0, 0), (math.pi / 2, 0, 0), (0, math.pi / 2, 0)):
        g.torus(r, 0.004, "leather_dark", (0, 0, 0), rot, 40, 5)
    export("ball", [g])

    g = Group("Hazard")
    r = 0.127
    g.ellipsoid((0, 0, 0), (r, r, r), "iron", 24, 16, deform=lambda p, d: p * (1 + noise.noise(d * 7.0) * 0.025))
    g.torus(r, 0.006, "steel", (0, 0, 0), (math.pi / 2, 0.4, 0), 36, 5)
    export("hazard", [g])

    core = Group("Core")
    core.ellipsoid((0, 0, 0), (0.0225, 0.0225, 0.0225), "glow_gold", 18, 12)
    for rot in ((math.pi / 2, 0, 0), (0.6, 0.6, 0)):
        core.torus(0.0228, 0.0012, "gold", (0, 0, 0), rot, 28, 5)
    wings = [Group("WingL", (0.022, 0, 0)), Group("WingR", (-0.022, 0, 0))]
    for g, s in zip(wings, (1, -1)):
        for i in range(5):
            ln, ang = 0.12 - i * 0.015, 0.5 - i * 0.22

            def feather(u, v, ln=ln, ang=ang, i=i, s=s):
                w = 0.008 * math.sin(math.pi * min(0.98, u * 0.9 + 0.08))
                x = 0.022 + u * ln * math.cos(ang)
                y = i * 0.004 + u * u * 0.035 + (v - 0.5) * w * 2
                return (x * s, y, u * ln * math.sin(ang))

            g.sheet(feather, 7, 2, "feather")
    export("wisp", [core] + wings)


# ------------------------------------------------------------------ hoops

def hoop():
    """A plain gilded ring, 2 m inside, on a slender pole."""
    ring, pole, base = Group("Ring"), Group("Pole", (0, 0, -1.06)), Group("Base")
    side = (0, math.pi / 2, 0)
    ring.torus(1.06, 0.06, "gold", (0, 0, 0), side, 64, 12)
    ring.torus(1.15, 0.018, "gold", (0, 0, 0), side, 64, 6)
    ring.loft([(0, 0, -1.32), (0, 0, -1.2), (0, 0, -1.08)], [0.075, 0.15, 0.07], "gold", 12, 3)
    # unit-height pole below the ring; the game scales it to reach the ground
    pole.loft([(0, 0, -1.06), (0, 0, -2.06)], [0.065, 0.085], "gold", 12, 1)
    base.loft([(0, 0, 0), (0, 0, 0.35), (0, 0, 0.4), (0, 0, 1.0)], [0.55, 0.5, 0.34, 0.12], "stone", 8, 1)
    export("hoop", [ring, pole, base])


# ------------------------------------------------------------------ stadium

def pointed_arch(g, mat, centre, width, rise, thick, depth, axis="x", steps=9):
    """Gothic arch of voussoirs. `axis` is the wall's running direction."""
    cx, cy, cz = centre
    half = width / 2
    for s in (1, -1):
        pts = []
        for i in range(steps + 1):
            t = i / steps
            along = half * s * math.cos(t * math.pi / 2)
            up = rise * math.sin(t * math.pi / 2) ** 0.85
            pts.append((along, up))
        for (a0, u0), (a1, u1) in zip(pts, pts[1:]):
            mid, ang = ((a0 + a1) / 2, (u0 + u1) / 2), math.atan2(u1 - u0, a1 - a0)
            length = math.hypot(a1 - a0, u1 - u0) * 1.04
            if axis == "x":
                g.box((length, depth, thick), mat, (cx + mid[0], cy, cz + mid[1]), (0, -ang, 0), 0.06)
            else:
                g.box((depth, length, thick), mat, (cx, cy + mid[0], cz + mid[1]), (ang, 0, 0), 0.06)


def banner(g, colour, top, width, height, axis, face):
    """Hanging cloth with swallow tail, gold rod, border and crest. `face` = +1/-1 outward normal sign."""
    x, y, z = top

    def place(a, b, out=0.0):
        wave = math.sin(a * 2.4 + z) * 0.12 * (-b / height) + out
        return (x + a, y + wave * face, z + b) if axis == "x" else (x + wave * face, y + a, z + b)

    def cloth(u, v):
        a = (u - 0.5) * width
        return place(a, -v * height - (1 - abs(u - 0.5) * 2) * -0.5 * v ** 6 - abs(u - 0.5) * 0.9 * v ** 6)

    g.sheet(cloth, 8, 10, colour)
    g.loft([place(-width * 0.62, 0.1), place(width * 0.62, 0.1)], [0.09, 0.09], "gold", 8, 1)
    for s in (-1, 1):
        g.ellipsoid(place(width * 0.64 * s, 0.1), (0.16, 0.16, 0.16), "gold", 8, 6)
        g.loft([place(width * 0.42 * s, -b, 0.06) for b in (0.2, height * 0.45, height * 0.82)], [0.05] * 3, "gold", 6, 3)
    for k, r in enumerate((width * 0.26, width * 0.17)):
        pts = [place(math.sin(math.tau * i / 8) * r, -height * 0.4 + math.cos(math.tau * i / 8) * r, 0.1) for i in range(9)]
        g.loft(pts, [0.05 - k * 0.01] * 9, "gold", 6, 1, False, (0, 1, 0))
    for i in range(8):
        a = math.tau * i / 8
        r = width * (0.17 if i % 2 else 0.09)
        g.loft([place(0, -height * 0.4, 0.11), place(math.sin(a) * r, -height * 0.4 + math.cos(a) * r, 0.11)],
               [0.07, 0.01], "gold", 5, 1)


def octagon_tower(stone, roof, flags, x, y, h, r, colour):
    stone.loft([(x, y, 0), (x, y, 2), (x, y, 2.4), (x, y, h)], [r * 1.18, r * 1.08, r, r * 0.9], "stone", 12, 1)
    for z in (h * 0.36, h * 0.68):
        stone.loft([(x, y, z), (x, y, z + 0.5)], [r * 1.07, r * 1.07], "stone_dark", 12, 1)
    stone.loft([(x, y, h - 0.6), (x, y, h + 0.6), (x, y, h + 1.0)], [r * 0.9, r * 1.14, r * 1.14], "stone_dark", 12, 1)
    stone.loft([(x, y, h + 1.0), (x, y, h + 4.2)], [r * 0.98, r * 0.98], "stone", 12, 1)
    for i in range(12):
        a = math.tau * (i + 0.5) / 12
        c, s = math.cos(a), math.sin(a)
        stone.box((0.5, 0.7, 1.0), "stone_dark", (x + c * r * 1.1, y + s * r * 1.1, h + 1.5), (0, 0, a), 0.08)
        if i % 2 == 0:
            for z, tall in ((h * 0.2, 1.6), (h * 0.5, 2.0), (h * 0.82, 1.6), (h + 2.4, 1.8)):
                rr = r * (0.97 if z < h else 0.99)
                px, py = x + c * rr * 0.98, y + s * rr * 0.98
                stone.box((0.25, 0.55, tall), "dark", (px, py, z), (0, 0, a))
                pointed_arch(stone, "stone_dark", (px + c * 0.1, py + s * 0.1, z + tall / 2), 0.9, 0.6, 0.18, 0.3,
                             "y" if abs(c) > 0.7 else "x", 3)
    roof.loft([(x, y, h + 4.0), (x, y, h + 4.8), (x, y, h + 8), (x, y, h + 13.5)],
              [r * 1.28, r * 0.95, r * 0.45, 0.06], "roof", 16, 4)
    for i in range(4):
        a = math.tau * (i + 0.5) / 4
        px, py = x + math.cos(a) * r * 1.05, y + math.sin(a) * r * 1.05
        roof.loft([(px, py, h + 3), (px, py, h + 5.6)], [0.55, 0.55], "stone", 8, 1)
        roof.loft([(px, py, h + 5.4), (px, py, h + 9)], [0.8, 0.02], "roof", 8, 1)
    flags.loft([(x, y, h + 13), (x, y, h + 17)], [0.09, 0.05], "gold", 6, 1)
    flags.ellipsoid((x, y, h + 17.1), (0.22, 0.22, 0.22), "gold", 8, 6)
    flags.sheet(lambda u, v: (x + u * 4.2, y + math.sin(u * 7) * 0.3 * u,
                              h + 16.8 - v * 1.6 * (1 - u * 0.85) - u * u * 0.7), 10, 2, colour)


def height_at(x, y):
    """Terrain: flat around the arena, rising into ridged mountains."""
    d = math.hypot(x * 0.85, y)
    t = min(max((d - 105) / 260, 0.0), 1.0)
    if t == 0.0:
        return -0.35
    p = V((x / 165.0, y / 165.0, 0.37))
    ridge = max(0.0, 1.0 - abs(noise.fractal(p, 0.9, 2.1, 5)) * 0.75)
    detail = noise.fractal(p * 3.1, 1.0, 2.0, 4)
    peak = noise.noise(V((x / 190.0 + 9, y / 190.0, 0))) * 0.5 + 0.75
    return -0.35 + (t ** 1.35) * (ridge ** 1.5 * 92 * peak + detail * 11) + t * 6


def terrain():
    g = Group("Terrain")
    seg, radii = 288, [0, 60, 90, 108] + [118 + i * 5.0 for i in range(1, 73)]
    verts, faces = [], []
    for r in radii:
        for k in range(seg):
            x, y = math.cos(math.tau * k / seg) * r, math.sin(math.tau * k / seg) * r
            verts.append((x, y, height_at(x, y)))
    for i in range(len(radii) - 1):
        for k in range(seg):
            a, b = i * seg + k, i * seg + (k + 1) % seg
            faces.append((a, a + seg, b + seg, b))
    g.mesh(verts, faces, "terrain")
    trees = []
    while len(trees) < 2600:
        a, d = random.uniform(0, math.tau), random.uniform(84, 300)
        x, y = math.cos(a) * d, math.sin(a) * d
        if abs(x) < 80 and abs(y) < 68:
            continue
        if math.hypot(x - 232, y - 70) < 58 or math.hypot(x + 250, y + 95) < 58:
            continue
        z = height_at(x, y)
        if z > 46 or noise.noise(V((x / 45, y / 45, 2))) < -0.02:
            continue
        # Godot coordinates: (x, z_up, -y)
        trees.append([round(x, 1), round(z - 0.3, 1), round(-y, 1), round(random.uniform(5.5, 11.0), 1)])
    with open(os.path.join(OUT, "trees.json"), "w") as f:
        json.dump(trees, f, separators=(",", ":"))
    return g


def castle(stone, roof, flags, cx, cy):
    """Distant keep on a rocky crag: curtain walls, great hall, clustered spires."""
    base = 34
    for k in range(3):
        crag = [(cx + noise.noise(V((i, k, 0.5))) * 6, cy + noise.noise(V((k, i, 1.5))) * 6, i * base / 4) for i in range(5)]
        ox, oy = (0, -26, 24)[k], (0, 16, -18)[k]
        stone.loft([(x + ox, y + oy, z) for x, y, z in crag],
                   [46 - k * 14, 36 - k * 11, 31 - k * 9, 27 - k * 8, 23 - k * 7], "rock", 11, 2)
    for x, y, w, d, h in ((0, 0, 34, 14, 20), (-14, 12, 14, 18, 14), (16, -10, 12, 16, 16)):
        stone.box((w, d, h), "stone", (cx + x, cy + y, base + h / 2 - 1), bevel=0.5)
        for s in (1, -1):
            roof.box((w + 1, d * 0.62, 0.8), "roof", (cx + x, cy + y + s * d * 0.23, base + h + d * 0.19), (-s * 0.72, 0, 0))
        for i in range(int(w // 4)):
            stone.box((1.2, d + 0.6, 4.5), "dark", (cx + x - w / 2 + 3 + i * 4, cy + y, base + h * 0.55))
    for x, y, h, r in ((-20, -8, 34, 4), (-4, 6, 52, 5), (10, 2, 42, 3.6), (22, -12, 30, 3.4), (-22, 16, 26, 3), (20, 14, 24, 3)):
        stone.loft([(cx + x, cy + y, base - 4), (cx + x, cy + y, base + h)], [r, r * 0.86], "stone", 10, 1)
        stone.loft([(cx + x, cy + y, base + h - 1), (cx + x, cy + y, base + h + 1)], [r * 1.15, r * 1.15], "stone_dark", 10, 1)
        roof.loft([(cx + x, cy + y, base + h + 1), (cx + x, cy + y, base + h + r * 1.6), (cx + x, cy + y, base + h + r * 4.6)],
                  [r * 1.3, r * 0.6, 0.1], "roof", 10, 3)
        flags.loft([(cx + x, cy + y, base + h + r * 4.4), (cx + x, cy + y, base + h + r * 5.4)], [0.25, 0.1], "gold", 5, 1)


TOWERS = [(x, y, h, w) for sx in (-1, 1) for x, y, h, w in (
    (sx * 66, -13, 17.0, 4.6), (sx * 66, 13, 17.0, 4.6), (sx * 62, -34, 22.0, 5.0), (sx * 62, 34, 22.0, 5.0),
    (sx * 50, -52, 26.0, 4.4), (sx * 50, 52, 26.0, 4.4), (sx * 30, -60, 20.0, 4.0), (sx * 30, 60, 20.0, 4.0))]


def arena_wall(wood, cloth):
    """Low oval barrier: timber posts hung with padded house cloth."""
    n = 92

    def at(k, out=0.0):
        a = math.tau * k / n
        c, s = math.cos(a), math.sin(a)
        return ((60 + out) * math.copysign(abs(c) ** 0.4, c), (35.2 + out) * math.copysign(abs(s) ** 0.4, s))

    for k in range(n):
        (x0, y0), (x1, y1) = at(k), at(k + 1)
        side = "red" if (x0 + x1) < 0 else "blue"
        mat = ("banner_" if k % 4 < 3 else "sash_") + side
        cloth.sheet(lambda u, v: (x0 + (x1 - x0) * u, y0 + (y1 - y0) * u, 2.3 - v * 2.2 - 0.18 * math.sin(math.pi * u) * (1 - v)), 4, 1, mat)
        wood.loft([(x0, y0, 0), (x0, y0, 2.7)], [0.16, 0.13], "wood", 8, 1)
        wood.ellipsoid((x0, y0, 2.75), (0.2, 0.2, 0.2), "gold", 8, 6)
        for z in (0.12, 2.42):
            wood.loft([(x0, y0, z), (x1, y1, z)], [0.08, 0.08], "planks", 6, 1)


def pitch_tower(wood, cloth, roof, flags, x, y, h, w, side):
    """Tall timber spectator tower: braced legs, striped house drapery, a covered gallery and a tented roof."""
    yaw = math.atan2(y, x) + math.pi / 2  # local -y faces the pitch centre
    c, s = math.cos(yaw), math.sin(yaw)

    def place(u, v, z):
        return (x + u * c - v * s, y + u * s + v * c, z)

    half = w / 2
    for su in (-1, 1):
        for sv in (-1, 1):
            wood.loft([place(su * half * 1.35, sv * half * 1.35, 0), place(su * half, sv * half, h)], [0.28, 0.2], "wood", 8, 1)
            wood.loft([place(su * half, sv * half, h), place(su * half, sv * half, h + 3.4)], [0.14, 0.14], "wood", 8, 1)
    z = 0.4
    while z < h - 3.5:  # cross braces
        k0, k1 = 1.35 - 0.35 * z / h, 1.35 - 0.35 * (z + 3.4) / h
        for a, b in (((-1, -1), (1, -1)), ((1, -1), (1, 1)), ((1, 1), (-1, 1)), ((-1, 1), (-1, -1))):
            for p, q in ((a, b), (b, a)):
                wood.loft([place(p[0] * half * k0, p[1] * half * k0, z), place(q[0] * half * k1, q[1] * half * k1, z + 3.4)],
                          [0.09, 0.09], "wood", 5, 1)
        z += 3.4
    drop = min(h * 0.62, 13.0)
    for face in range(4):  # drapery in upright stripes, scalloped at the hem
        a = math.pi / 2 * face
        for i in range(5):
            mat = ("banner_" if i % 2 == 0 else "sash_") + side

            def fold(u, v, i=i, a=a):
                t = (i + u) / 5
                k = 1.0 + 0.35 * v * drop / h
                px, py = (t - 0.5) * w * k, -(half * k + 0.22 + 0.08 * math.sin(t * math.pi * 10) * v)
                qx, qy = px * math.cos(a) - py * math.sin(a), px * math.sin(a) + py * math.cos(a)
                return place(qx, qy, h - 0.2 - v * (drop + 1.2 * math.sin(math.pi * u) * (v > 0.99)))

            cloth.sheet(fold, 3, 6, mat)
    wood.mesh([place(su * (half + 0.5), sv * (half + 0.5), h) for su, sv in ((-1, -1), (1, -1), (1, 1), (-1, 1))],
              [(0, 1, 2, 3)], "planks", False)
    for zz in (h + 0.05, h + 1.1):  # gallery rail
        ring = [place(su * (half + 0.45), sv * (half + 0.45), zz) for su, sv in ((-1, -1), (1, -1), (1, 1), (-1, 1), (-1, -1))]
        for a, b in zip(ring, ring[1:]):
            wood.loft([a, b], [0.09, 0.09], "planks", 6, 1)
    top, eave = h + 3.3, half + 1.0
    corners = [place(su * eave, sv * eave, top) for su, sv in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
    apex = place(0, 0, top + w * 1.15)
    for i in range(4):  # tented roof in alternating panels
        a, b = V(corners[i]), V(corners[(i + 1) % 4])
        for k in range(4):
            p, q = a.lerp(b, k / 4), a.lerp(b, (k + 1) / 4)
            cloth.mesh([p, q, V(apex)], [(0, 1, 2)], ("banner_" if k % 2 == 0 else "sash_") + side, False)
        roof.loft([a, b], [0.14, 0.14], "roof", 6, 1)
    wood.loft([apex, place(0, 0, top + w * 1.15 + 3.0)], [0.1, 0.06], "wood", 6, 1)
    flags.sheet(lambda u, v: place(u * 2.6, math.sin(u * 5) * 0.25 * u, top + w * 1.15 + 2.9 - v * 0.9 * (1 - u * 0.8) - u * 0.3), 8, 1, "banner_" + side)


def stadium():
    stone, roof, wood = Group("Stone"), Group("Roofs"), Group("Timber")
    flags, cloth = Group("Flags"), Group("Drapes")
    arena_wall(wood, cloth)
    towers = []
    for x, y, h, w in TOWERS:
        pitch_tower(wood, cloth, roof, flags, x, y, h, w, "red" if x < 0 else "blue")
        towers.append([x, round(h + 0.35, 2), -y, round(math.atan2(-x, y), 3)])  # Godot coordinates and yaw
    with open(os.path.join(OUT, "towers.json"), "w") as f:
        json.dump(towers, f, separators=(",", ":"))
    # timber stands along the long sides
    for s in (-1, 1):
        wood.box((86, 1.0, 1.4), "planks", (0, s * 35.6, 2.6))
        for tier in range(5):
            y = s * (37.2 + tier * 2.5)
            z = 2.4 + tier * 1.7
            wood.box((86, 2.5, 0.22), "planks", (0, y, z), bevel=0.03)
            wood.box((86, 0.18, 1.6), "planks", (0, y + s * 1.2, z + 0.75))
            wood.box((86, 0.55, 0.16), "planks", (0, y + s * 0.55, z + 0.62))
        for i in range(16):
            x = -42 + i * 5.6
            wood.loft([(x, s * 36, 0), (x, s * 36, 3)], [0.24, 0.22], "wood", 8, 1)
            wood.loft([(x, s * 49.6, 0), (x, s * 49.6, 15.4)], [0.3, 0.24], "wood", 8, 1)
            wood.loft([(x, s * 36, 0.2), (x, s * 49.6, 10)], [0.12, 0.12], "wood", 6, 1)
            wood.loft([(x, s * 49.6, 13), (x, s * 46.5, 15.0)], [0.11, 0.11], "wood", 6, 1)
        # pitched slate canopy with scalloped valance
        roof.box((87, 6.4, 0.25), "roof", (0, s * 47.2, 15.9), (math.radians(-17 * s), 0, 0))
        roof.box((87, 4.0, 0.25), "roof", (0, s * 51.5, 16.3), (math.radians(20 * s), 0, 0))
        wood.box((87, 0.4, 0.4), "wood", (0, s * 44.2, 14.9))
        for i in range(30):
            x0 = -43.5 + i * 2.9
            colour = "banner_red" if x0 < -3 else "banner_blue" if x0 > 0 else "gold"
            cloth.sheet(lambda u, v, x0=x0: (x0 + u * 2.7, s * 44.15, 14.75 - v * (0.55 + 0.6 * math.sin(math.pi * u))),
                        6, 1, colour)
            cloth.sheet(lambda u, v, x0=x0: (x0 + u * 2.7, s * (35.05 - 0.1 * math.sin(u * math.pi)),
                                             3.2 - v * (1.1 + 0.8 * math.sin(math.pi * u))), 6, 3, colour)
        for x in (-35, -21, -7, 7, 21, 35):
            banner(flags, "banner_red" if x < 0 else "banner_blue", (x, s * 50.2, 13.6), 2.4, 6.0, "x", -s)
    # distant keeps
    castle(stone, roof, flags, 232, 70)
    castle(stone, roof, flags, -250, -95)
    export("stadium", [stone, roof, wood, flags, cloth, terrain()])


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    os.makedirs(SRC, exist_ok=True)
    open(os.path.join(SRC, ".gdignore"), "a").close()
    balls()
    hoop()
    stadium()
    print("ASSETS DONE")
