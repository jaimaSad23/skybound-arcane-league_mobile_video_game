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
    "dark": (0.008, 0.008, 0.01), "banner_red": (0.3, 0.015, 0.02), "banner_blue": (0.015, 0.06, 0.27),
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


# ------------------------------------------------------------------ rider

def head_parts(head, c, helmet=True):
    c = V(c)

    def face(p, d):
        if d.z < -0.35:  # jaw narrows toward the chin
            k = (-d.z - 0.35) / 0.65
            p.x *= 1 - 0.38 * k
            p.y = p.y * (1 - 0.15 * k) - 0.012 * k
        return p

    head.ellipsoid(c, (0.092, 0.105, 0.128), "skin", 18, 14, face)
    head.loft([c + V((0, -0.098, 0.025)), c + V((0, -0.124, -0.022)), c + V((0, -0.1, -0.034))],
              [0.009, 0.016, 0.008], "skin", 8, 2)
    for s in (1, -1):
        head.ellipsoid(c + V((0.033 * s, -0.096, 0.012)), (0.012, 0.006, 0.008), "eye", 8, 5)
        head.loft([c + V((0.012 * s, -0.108, 0.033)), c + V((0.055 * s, -0.096, 0.036))], [0.006, 0.004], "hair", 6, 1)
        head.ellipsoid(c + V((0.093 * s, 0.005, -0.005)), (0.014, 0.022, 0.032), "skin", 8, 6)
    head.loft([c + V((-0.028, -0.093, -0.058)), c + V((0, -0.101, -0.056)), c + V((0.028, -0.093, -0.058))],
              [0.004, 0.007, 0.004], "leather", 6, 2)
    if not helmet:
        head.ellipsoid(c + V((0, 0.012, 0.022)), (0.106, 0.118, 0.13), "hair", 16, 10,
                       keep=lambda p: p.z > 0.05 or p.y > 0.035)
        return
    head.ellipsoid(c + V((0, 0.008, 0.016)), (0.108, 0.122, 0.135), "leather", 20, 14,
                   keep=lambda p: p.z > 0.045 or (p.y > 0.0 and p.z > -0.1))
    head.torus(0.108, 0.01, "gold", c + V((0, 0.004, 0.058)), (-0.12, 0, 0), 24, 6)
    head.loft([c + V((0, -0.11, 0.075)), c + V((0, -0.03, 0.155)), c + V((0, 0.08, 0.135)),
               c + V((0, 0.13, 0.05))], [0.008, 0.012, 0.012, 0.007], "gold", 6, 4)
    for s in (1, -1):  # cheek guards
        head.loft([c + V((0.098 * s, -0.035, 0.045)), c + V((0.09 * s, -0.055, -0.035)),
                   c + V((0.055 * s, -0.075, -0.095))], [(0.008, 0.028), (0.007, 0.022), (0.004, 0.006)], "leather", 8, 3)


def rider():
    body = Group("Body")
    head = Group("Head", (0, -0.17, 0.9))
    arm_l, arm_r = Group("ArmL", (0.2, -0.11, 0.73)), Group("ArmR", (-0.2, -0.11, 0.73))
    fore_l = Group("ForeL", (0.29, -0.27, 0.45), arm_l)
    fore_r = Group("ForeR", (-0.29, -0.27, 0.45), arm_r)
    cape = Group("Cape", (0, 0.03, 0.8))
    broom = Group("Broom")

    # torso: tunic, leather jerkin, belt, tabard
    spine = [(0, 0.17, 0.17), (0, 0.11, 0.3), (0, 0.04, 0.45), (0, -0.04, 0.61), (0, -0.11, 0.73), (0, -0.15, 0.82)]
    body.loft(spine, [(0.14, 0.11), (0.125, 0.095), (0.14, 0.1), (0.19, 0.12), (0.2, 0.105), (0.07, 0.06)], "team", 16, 4)
    body.loft(spine[1:5], [(0.132, 0.103), (0.148, 0.11), (0.198, 0.128), (0.195, 0.113)], "leather", 16, 4, False)
    body.loft([(0, 0.135, 0.255), (0, 0.105, 0.315)], [(0.152, 0.12), (0.148, 0.117)], "leather_dark", 16, 1, False)
    body.ellipsoid((0, -0.0, 0.29), (0.032, 0.014, 0.028), "gold", 10, 6)
    body.ellipsoid((0, -0.165, 0.6), (0.045, 0.012, 0.055), "gold", 8, 4, rot=(0.45, 0, 0))
    for i in range(4):
        z = 0.38 + i * 0.075
        body.loft([(-0.06, -0.075 - i * 0.022, z), (0, -0.092 - i * 0.022, z + 0.012), (0.06, -0.075 - i * 0.022, z)],
                  [0.005] * 3, "leather_dark", 6, 2)
    body.loft([(0, -0.14, 0.79), (0, -0.175, 0.87)], [(0.065, 0.063), (0.054, 0.054)], "skin", 14, 2)
    body.torus(0.064, 0.022, "team", (0, -0.142, 0.8), (0.45, 0, 0), 18, 7)
    body.sheet(lambda u, v: ((u - 0.5) * (0.22 + 0.1 * v), -0.04 - 0.16 * v + 0.02 * math.sin(u * 9) * v,
                             0.23 - 0.2 * v - 0.02 * abs(u - 0.5)), 8, 6, "team")
    body.ellipsoid((0, 0.16, 0.18), (0.14, 0.13, 0.1), "cloth", 16, 12)
    skirt = [(0, 0.135, 0.29), (0, 0.15, 0.22), (0, 0.155, 0.13)]
    body.loft(skirt, [(0.15, 0.12), (0.18, 0.15), (0.2, 0.17)], "team", 22, 4, False)
    body.loft([skirt[-1], (0, 0.156, 0.11)], [(0.203, 0.173), (0.205, 0.175)], "gold", 22, 1, False)
    for s in (1, -1):
        hip, knee, ankle = V((0.085 * s, 0.15, 0.17)), V((0.2 * s, -0.25, 0.08)), V((0.17 * s, -0.05, -0.33))
        body.loft([hip, hip.lerp(knee, 0.4) + V((0.012 * s, 0, 0.012)), hip.lerp(knee, 0.85), knee,
                   knee.lerp(ankle, 0.18), knee.lerp(ankle, 0.45), ankle],
                  [0.11, 0.094, 0.069, 0.066, 0.064, 0.062, 0.044], "cloth", 16, 5)
        # knee guard, tall boot, cuff and buckles
        body.ellipsoid(knee + V((0, -0.035, 0.008)), (0.05, 0.04, 0.062), "leather", 10, 8)
        body.loft([knee.lerp(ankle, 0.33), knee.lerp(ankle, 0.6), ankle + V((0, 0, 0.01))],
                  [0.075, 0.068, 0.054], "leather_dark", 16, 3)
        body.torus(0.076, 0.014, "leather", knee.lerp(ankle, 0.34), (-0.5, 0, 0), 16, 6)
        for t in (0.62, 0.8):
            body.torus(0.066, 0.007, "gold", knee.lerp(ankle, t), (-0.5, 0, 0), 14, 5)
        body.loft([ankle + V((0, 0.03, -0.0)), ankle + V((0, -0.04, -0.06)), ankle + V((0, -0.15, -0.08))],
                  [(0.052, 0.05), (0.056, 0.042), (0.034, 0.022)], "leather_dark", 12, 4)

    head_parts(head, (0, -0.195, 0.96))

    for s, arm, fore in ((1, arm_l, fore_l), (-1, arm_r, fore_r)):
        sh, el, ha = V((0.2 * s, -0.11, 0.73)), V((0.29 * s, -0.27, 0.45)), V((0.055 * s, -0.53, 0.13))
        arm.loft([sh, sh.lerp(el, 0.4), el, el.lerp(ha, 0.08)], [0.082, 0.07, 0.056, 0.045], "team", 16, 5)
        for i in range(3):  # layered pauldron
            arm.ellipsoid(sh + V((0.016 * s * (i + 1), -0.012 * i, 0.012 - 0.036 * i)),
                          (0.092 - 0.01 * i, 0.095 - 0.01 * i, 0.06), "steel" if i == 0 else "leather", 14, 8,
                          keep=lambda p: p.z > -0.012, rot=(0.25, 0.45 * s, 0))
        wrist = el.lerp(ha, 0.86)
        fore.loft([el.lerp(sh, 0.08), el, el.lerp(ha, 0.35), wrist], [0.05, 0.057, 0.053, 0.036], "team", 16, 4)
        fore.loft([el.lerp(ha, 0.28), el.lerp(ha, 0.55), el.lerp(ha, 0.82)], [0.062, 0.054, 0.043], "leather", 16, 3)
        for t in (0.3, 0.79):
            d = (ha - el).normalized()
            fore.torus(0.059 if t < 0.5 else 0.043, 0.008, "gold", el.lerp(ha, t),
                       V((0, 0, 1)).rotation_difference(d).to_euler(), 14, 5)
        fore.loft([wrist, ha + V((0.0, 0.01, 0.028))], [(0.04, 0.032), (0.054, 0.036)], "leather_dark", 12, 3)
        fore.ellipsoid(ha + V((0.012 * s, 0.0, 0.028)), (0.05, 0.062, 0.038), "leather_dark", 14, 10)
        for k in range(4):  # fingers wrapped around the handle
            y = -0.5 - k * 0.022
            fore.loft([(0.072 * s, y, 0.14), (0.04 * s, y, 0.155), (-0.012 * s, y, 0.135), (-0.02 * s, y, 0.075),
                       (0.012 * s, y, 0.038)], [0.014, 0.013, 0.013, 0.012, 0.01], "leather_dark", 8, 3)

    def cloak(u, v):
        x = (u - 0.5) * (0.44 + 0.56 * v)
        fold = math.sin(u * 19) * 0.035 * v + math.sin(u * 7 + 1.3) * 0.02 * v
        return (x, 0.0 + 0.68 * v - 0.11 * (1 - v) * math.cos((u - 0.5) * 3) + fold * 0.6,
                0.8 - 0.55 * v - (u - 0.5) ** 2 * 0.2 * (1 - v) + fold)

    cape.sheet(cloak, 28, 24, "team")
    for s in (1, -1):
        cape.ellipsoid((0.15 * s, -0.09, 0.79), (0.026, 0.022, 0.026), "gold", 8, 6)

    # broom: gnarled curved handle, bindings, bundled twigs
    handle = [(0, -1.5, 0.3), (0, -1.36, 0.19), (0, -1.1, 0.085), (0.012, -0.75, 0.085), (0, -0.4, 0.075),
              (-0.012, 0.0, 0.025), (0, 0.45, 0.005), (0, 0.9, 0.02)]
    broom.loft(handle, [0.012, 0.026, 0.033, 0.04, 0.036, 0.046, 0.042, 0.05], "wood", 12, 5)
    broom.torus(0.032, 0.012, "gold", (0, -1.42, 0.233), (math.radians(128), 0, 0), 14, 6)
    broom.ellipsoid((0, -1.515, 0.318), (0.024, 0.024, 0.032), "gold", 10, 8, rot=(0.8, 0, 0))
    for y in [-0.49 + i * 0.026 for i in range(-3, 4)] + [0.28 + i * 0.026 for i in range(5)]:
        z = 0.078 if y < 0 else 0.008
        broom.torus(0.042, 0.009, "leather_dark", (0, y, z), (math.pi / 2, 0, 0), 14, 5)
    for i in range(190):
        a, q = random.uniform(0, math.tau), random.random() ** 0.6
        dx, dz = math.cos(a), math.sin(a)
        spread = 0.05 + q * 0.2
        length = random.uniform(0.62, 0.98)
        broom.loft([(dx * 0.035 * q, 0.85, 0.02 + dz * 0.035 * q),
                    (dx * spread * 0.75, 0.85 + length * 0.42, 0.02 + dz * spread * 0.75),
                    (dx * spread + random.uniform(-0.03, 0.03), 0.85 + length, 0.02 + dz * spread - random.uniform(0, 0.05))],
                   [0.012, 0.009, 0.002], "bristle" if i % 5 else "wood", 4, 2, False)
    for y, r in ((0.89, 0.062), (0.99, 0.083), (1.08, 0.105)):
        broom.torus(r, 0.014, "gold" if y < 0.95 else "leather_dark", (0, y, 0.02), (math.pi / 2, 0, 0), 22, 6)
    export("rider", [body, head, arm_l, arm_r, fore_l, fore_r, cape, broom])


# ------------------------------------------------------------------ balls

def balls():
    g = Group("Ball")
    g.ellipsoid((0, 0, 0), (0.5, 0.5, 0.5), "ball", 28, 18)
    for rot in ((0, 0, 0), (math.pi / 2, 0, 0), (0, math.pi / 2, 0)):
        g.torus(0.5, 0.018, "leather_dark", (0, 0, 0), rot, 40, 5)
    for d in ((1, 1, 1), (-1, 1, 1), (1, -1, 1), (-1, -1, 1), (1, 1, -1), (-1, 1, -1), (1, -1, -1), (-1, -1, -1)):
        v = V(d).normalized() * 0.5
        g.torus(0.09, 0.016, "gold", v, V((0, 0, 1)).rotation_difference(v.normalized()).to_euler(), 14, 5)
    export("ball", [g])

    g = Group("Hazard")
    g.ellipsoid((0, 0, 0), (0.52, 0.52, 0.52), "iron", 20, 14,
                deform=lambda p, d: p * (1 + noise.noise(d * 3.0) * 0.14))
    for rot in ((0.3, 0.2, 0), (math.pi / 2, 0.7, 0), (0.4, math.pi / 2, 0.3)):
        g.torus(0.54, 0.022, "glow_purple", (0, 0, 0), rot, 36, 5)
        g.torus(0.6, 0.03, "iron", (0, 0, 0), (rot[0] + 0.8, rot[1], rot[2]), 36, 5)
    for _ in range(14):
        v = V((random.gauss(0, 1), random.gauss(0, 1), random.gauss(0, 1))).normalized()
        g.loft([v * 0.5, v * 0.78], [0.07, 0.004], "steel", 6, 1)
    export("hazard", [g])

    core = Group("Core")
    core.ellipsoid((0, 0, 0), (0.25, 0.25, 0.25), "glow_gold", 18, 12)
    for rot in ((math.pi / 2, 0, 0), (0, math.pi / 2, 0), (0.6, 0.6, 0)):
        core.torus(0.32, 0.014, "gold", (0, 0, 0), rot, 32, 5)
    wings = [Group("WingL", (0.25, 0, 0)), Group("WingR", (-0.25, 0, 0))]
    for g, s in zip(wings, (1, -1)):
        for i in range(6):
            ln, ang = 1.25 - i * 0.14, 0.45 - i * 0.2

            def feather(u, v, ln=ln, ang=ang, i=i, s=s):
                w = 0.09 * math.sin(math.pi * min(0.98, u * 0.9 + 0.08))
                x = 0.27 + u * ln * math.cos(ang)
                y = i * 0.05 + u * u * 0.4 + (v - 0.5) * w * 2
                z = u * ln * math.sin(ang) + math.sin(u * 3) * 0.08
                return (x * s, y, z)

            g.sheet(feather, 8, 2, "feather")
        g.loft([(0.25 * s, 0, 0), (0.7 * s, 0.05, 0.28), (1.35 * s, 0.35, 0.55)], [0.03, 0.02, 0.004], "gold", 6, 4)
    export("wisp", [core] + wings)


# ------------------------------------------------------------------ hoops

def hoop():
    ring, pole, base = Group("Ring"), Group("Pole", (0, 0, -2.6)), Group("Base")
    side = (0, math.pi / 2, 0)
    ring.torus(2.6, 0.24, "gold", (0, 0, 0), side, 72, 12)
    ring.torus(2.95, 0.09, "gold", (0, 0, 0), side, 72, 8)
    ring.torus(2.45, 0.04, "steel", (0, 0, 0), side, 72, 6)
    for i in range(24):
        a = math.tau * i / 24
        d = V((0, math.cos(a), math.sin(a)))
        ring.loft([d * 2.68, d * 2.9], [0.045, 0.045], "gold", 6, 1)
        ring.ellipsoid(d * 2.99, (0.07, 0.07, 0.07) if i % 3 else (0.11, 0.11, 0.11), "gold", 8, 6)
    for s in (1, -1):  # scrollwork under the ring
        ring.loft([(0, 0, -3.5), (0, 0.55 * s, -3.15), (0, 1.15 * s, -2.85), (0, 1.5 * s, -2.35), (0, 1.2 * s, -2.1)],
                  [0.1, 0.09, 0.07, 0.05, 0.02], "gold", 8, 5)
    ring.loft([(0, 0, -3.6), (0, 0, -3.1), (0, 0, -2.7)], [0.2, 0.34, 0.16], "gold", 14, 3)
    # unit-height pole below the ring; the game scales it to reach the ground
    pole.loft([(0, 0, -3.5), (0, 0, -3.6)], [0.17, 0.2], "gold", 12, 1)
    pole.mesh([(math.cos(math.tau * k / 16) * r, math.sin(math.tau * k / 16) * r, z)
               for z, rr in ((-2.6, 0.13), (-3.6, 0.22)) for k in range(16) for r in [rr * (1 if k % 2 else 0.85)]],
              [(k, (k + 1) % 16, 16 + (k + 1) % 16, 16 + k) for k in range(16)], "wood", False)
    base.loft([(0, 0, 0), (0, 0, 0.5), (0, 0, 0.55), (0, 0, 1.4), (0, 0, 1.7)], [1.1, 1.0, 0.75, 0.55, 0.3],
              "stone", 8, 1)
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
    t = min(max((d - 110) / 230, 0.0), 1.0)
    if t == 0.0:
        return -0.35
    p = V((x / 120.0, y / 120.0, 0.37))
    ridge = max(0.0, 1.0 - abs(noise.fractal(p, 0.9, 2.1, 5)) * 0.75)
    detail = noise.fractal(p * 3.1, 1.0, 2.0, 4)
    peak = noise.noise(V((x / 190.0 + 9, y / 190.0, 0))) * 0.5 + 0.75
    return -0.35 + (t ** 1.6) * (ridge ** 2.2 * 150 * peak + detail * 16) + t * 4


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
        z = height_at(x, y)
        if z > 46 or noise.noise(V((x / 45, y / 45, 2))) < -0.02:
            continue
        # Godot coordinates: (x, z_up, -y)
        trees.append([round(x, 1), round(z - 0.3, 1), round(-y, 1), round(random.uniform(5.5, 11.0), 1)])
    with open(os.path.join(OUT, "trees.json"), "w") as f:
        json.dump(trees, f, separators=(",", ":"))
    return g


def stadium():
    stone, roof, wood = Group("Stone"), Group("Roofs"), Group("Timber")
    flags, cloth = Group("Flags"), Group("Drapes")
    # perimeter walls, buttresses, crenels, blind arches
    for y, out in ((-33.4, -1), (33.4, 1)):
        stone.box((108, 1.4, 3.6), "stone", (0, y, 1.8), bevel=0.08)
        stone.box((108.6, 1.75, 0.3), "stone_dark", (0, y, 3.72), bevel=0.08)
        for i in range(19):
            x = -54 + i * 6
            stone.box((0.9, 2.0, 3.2), "stone_dark", (x, y, 1.6), bevel=0.14)
            stone.box((1.1, 2.2, 0.35), "stone", (x, y, 3.3), bevel=0.1)
            if i < 18:
                pointed_arch(stone, "stone_dark", (x + 3, y - out * 0.72, 1.1), 3.8, 1.9, 0.22, 0.25, "x", 6)
    for x in (-54, 54):
        colour = "banner_red" if x < 0 else "banner_blue"
        out = -1 if x < 0 else 1
        stone.box((1.4, 68, 3.6), "stone", (x, 0, 1.8), bevel=0.08)
        stone.box((1.75, 68.4, 0.3), "stone_dark", (x, 0, 3.72), bevel=0.08)
        for i in range(17):
            stone.box((1.9, 1.0, 0.8), "stone_dark", (x, -32 + i * 4, 4.2), bevel=0.1)
        # gothic arcade and gatehouse behind each goal
        ax = x + out * 7
        for i in range(-3, 4):
            y = i * 9
            stone.loft([(ax, y, 0), (ax, y, 0.8), (ax, y, 1.0), (ax, y, 9.6), (ax, y, 10.2)],
                       [1.5, 1.4, 0.9, 0.82, 1.15], "stone", 8, 1)
            for dy, dx in ((0.95, 0), (-0.95, 0), (0, 0.95), (0, -0.95)):
                stone.loft([(ax + dx, y + dy, 0.9), (ax + dx, y + dy, 9.8)], [0.26, 0.26], "stone_dark", 8, 1)
            stone.box((1.8, 1.8, 9), "stone", (ax, y, 14.6), bevel=0.2)
            roof.loft([(ax, y, 19), (ax, y, 20), (ax, y, 25)], [1.3, 0.8, 0.02], "roof", 8, 3)
            flags.ellipsoid((ax, y, 25.1), (0.2, 0.2, 0.2), "gold", 8, 6)
        for i in range(-3, 3):
            y = i * 9 + 4.5
            pointed_arch(stone, "stone_dark", (ax, y, 9.8), 8.0, 5.2, 0.8, 1.5, "y")
            pointed_arch(stone, "stone", (ax, y, 9.8), 6.8, 4.4, 0.35, 0.9, "y")
            stone.torus(0.9, 0.22, "stone_dark", (ax, y, 16.6), (0, math.pi / 2, 0), 16, 6)
        stone.box((1.6, 55, 0.7), "stone_dark", (ax, 0, 15.4), bevel=0.15)
        stone.box((1.4, 55, 1.2), "stone", (ax, 0, 18.3), bevel=0.15)
        for i in range(28):
            stone.box((1.5, 0.9, 0.9), "stone_dark", (ax, -27 + i * 2, 19.3), bevel=0.1)
        for y in (-18, -9, 9, 18):
            banner(flags, colour, (ax - out * 1.7, y, 9.2), 2.6, 6.5, "y", -out)
        for y in (-22, 0, 22):
            banner(flags, colour, (x - out * 0.95, y, 3.5), 2.4, 2.9, "y", -out)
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
    for x in (-60, 60):
        for y in (-50, 50):
            octagon_tower(stone, roof, flags, x, y, 26, 4.4, "banner_red" if x < 0 else "banner_blue")
    for y in (-56, 56):
        octagon_tower(stone, roof, flags, 0, y, 22, 3.6, "gold")
        for x in (-30, 30):
            octagon_tower(stone, roof, flags, x, y, 17, 2.8, "banner_red" if x < 0 else "banner_blue")
    # distant keeps
    for x, y, h in ((-30, 170, 34), (-16, 178, 46), (0, 172, 30), (175, -40, 36), (186, -22, 28)):
        octagon_tower(stone, roof, flags, x, y, h, 6, "banner_red")
    stone.box((46, 10, 18), "stone", (-16, 176, 9), bevel=0.4)
    export("stadium", [stone, roof, wood, flags, cloth, terrain()])


# ------------------------------------------------------------------ sprites (trees, spectators)

def render(path, width, height, ortho, centre):
    sc = bpy.context.scene
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
    cam.data.type = 'ORTHO'
    cam.data.ortho_scale = ortho
    cam.location = (centre[0], centre[1] - 20, centre[2])
    cam.rotation_euler = (math.pi / 2, 0, 0)
    sc.collection.objects.link(cam)
    sc.camera = cam
    for energy, rot in ((3.2, (0.9, 0.0, 0.7)), (1.0, (1.2, 0.0, -1.2))):
        sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", 'SUN'))
        sun.data.energy = energy
        sun.rotation_euler = rot
        sc.collection.objects.link(sun)
    world = bpy.data.worlds.new("W")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.5, 0.55, 0.7, 1)
    world.node_tree.nodes["Background"].inputs[1].default_value = 0.7
    sc.world = world
    sc.render.engine = 'CYCLES'
    sc.cycles.samples = 24
    sc.render.film_transparent = True
    sc.view_settings.view_transform = 'Standard'
    sc.render.resolution_x, sc.render.resolution_y = width, height
    sc.render.filepath = path
    bpy.ops.render.render(write_still=True)


def sprites():
    fir = Group("Fir")
    fir.loft([(0, 0, 0), (0, 0, 5), (0, 0, 9.6)], [0.22, 0.13, 0.02], "wood", 8, 2)
    for i in range(520):
        t = random.random()
        z = 1.2 + t * 8.4
        a = random.uniform(0, math.tau)
        ln = (1 - t) * 2.5 + 0.25 + random.uniform(-0.2, 0.2)
        d = V((math.cos(a), math.sin(a), 0))
        side = V((-d.y, d.x, 0))
        base, tip = V((0, 0, z)), V((0, 0, z - ln * 0.38)) + d * ln
        for k in range(7):
            p = base.lerp(tip, (k + 1) / 7.5)
            w = ln * 0.2 * (1 - k / 9)
            for s in (1, -1):
                q = p + side * w * s + d * w * 0.8 - V((0, 0, w * 0.45))
                fir.mesh([p - d * 0.09, q, p + d * 0.09], [(0, 1, 2)], "needle", False)
    scene("fir", [fir])
    render(os.path.join(OUT, "textures", "tree.png"), 256, 512, 10.0, (0, 0, 5.0))
    # four seated spectators in one atlas; tunics are white so the game can tint them
    COLORS["team"] = (0.75, 0.72, 0.68)
    groups = []
    for i in range(4):
        x = i * 0.9 - 1.35
        b, h = Group("B%d" % i), Group("H%d" % i)
        b.loft([(x, 0, 0.3), (x, 0, 0.6), (x, 0, 0.86), (x, 0, 0.95)], [(0.2, 0.14), (0.18, 0.12), (0.25, 0.14), (0.07, 0.07)],
               "team", 14, 3)
        for s in (1, -1):
            hand = (x + (0.05 if i != 2 else 0.34) * s, -0.2, 0.5 if i != 2 else 1.18)
            b.loft([(x + 0.23 * s, 0, 0.86), (x + 0.3 * s, -0.06, 0.62 if i != 2 else 0.9), hand],
                   [0.075, 0.06, 0.042], "team", 10, 3)
            b.ellipsoid(hand, (0.048, 0.048, 0.058), "skin", 8, 6)
            b.loft([(x + 0.1 * s, 0, 0.3), (x + 0.14 * s, -0.3, 0.3), (x + 0.13 * s, -0.3, -0.05)],
                   [0.1, 0.085, 0.06], "cloth" if i % 2 else "leather", 10, 3)
        COLORS["team"] = (0.75, 0.72, 0.68)
        head_parts(h, (x, -0.01, 1.11), helmet=i == 3)
        groups += [b, h]
    scene("crowd", groups)
    render(os.path.join(OUT, "textures", "crowd.png"), 768, 320, 3.6, (0, 0, 0.62))
    print("SPRITES DONE")


os.makedirs(OUT, exist_ok=True)
os.makedirs(SRC, exist_ok=True)
open(os.path.join(SRC, ".gdignore"), "a").close()
rider()
balls()
hoop()
stadium()
sprites()
print("ASSETS DONE")
