"""Riders from the CC0 MakeHuman base mesh and rig, costumed, posed astride a broom and skinned; plus three brooms.
Usage: blender --background --factory-startup --python tools/gen_riders.py -- <dir with mh/, pack/, targets/> <m|f>"""
import json
import math
import os
import random
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector, noise

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_assets as A  # noqa: E402

V = Vector
DL = sys.argv[sys.argv.index("--") + 1]
MH, PACK = os.path.join(DL, "mh"), os.path.join(DL, "pack")
random.seed(5)

SEX = sys.argv[sys.argv.index("--") + 2]
WORD = {"m": "male", "f": "female"}[SEX]
HAIR = {"m": ["short01", "short02", "short03", "afro01"], "f": ["long01", "ponytail01", "bob01", "braid01"]}[SEX]


def conv(x, y, z):
    return V((x, -z, y)) * 0.1


def read_obj(path):
    verts, uvs, faces, group = [], [], [], None
    with open(path) as f:
        for line in f:
            p = line.split()
            if not p:
                continue
            if p[0] == "v":
                verts.append(conv(*map(float, p[1:4])))
            elif p[0] == "vt":
                uvs.append((float(p[1]), float(p[2])))
            elif p[0] == "g":
                group = p[1]
            elif p[0] == "f":
                idx = [q.split("/") for q in p[1:]]
                faces.append((group, [int(q[0]) - 1 for q in idx],
                              [int(q[1]) - 1 if len(q) > 1 and q[1] else 0 for q in idx]))
    return verts, uvs, faces


VERTS, UVS, FACES = read_obj(os.path.join(MH, "base.obj"))
# CC0 MakeHuman shape targets give the two bodies and faces their own proportions
for target in ("caucasian-%s-young" % WORD, "universal-%s-young-averagemuscle-averageweight" % WORD):
    for line in open(os.path.join(DL, "targets", target + ".target")):
        p = line.split()
        if len(p) == 4 and p[0].isdigit():
            VERTS[int(p[0])] += conv(*map(float, p[1:4]))
BODY = [f for f in FACES if f[0] == "body"]
NBODY = max(i for f in BODY for i in f[1]) + 1
SKEL = json.load(open(os.path.join(MH, "default.mhskel")))


def joint(name):
    ids = SKEL["joints"][name]
    return sum((VERTS[i] for i in ids), V()) / len(ids)


def mh_head(bone):
    return joint(SKEL["bones"][bone]["head"])


def mh_tail(bone):
    return joint(SKEL["bones"][bone]["tail"])


def mybone(n):
    side = "." + n[-1] if n.endswith((".L", ".R")) else ""
    b = n.split(".")[0]
    if b.startswith("upperarm"):
        return "upperarm" + side
    if b.startswith("lowerarm"):
        return "forearm" + side
    if b.startswith(("wrist", "metacarpal", "finger1")):
        return "hand" + side
    if b.startswith("finger"):
        return ("curl1" if b.endswith("-1") else "curl2") + side
    if b.startswith("upperleg"):
        return "thigh" + side
    if b.startswith("lowerleg"):
        return "shin" + side
    if b.startswith(("foot", "toe")):
        return "foot" + side
    if b in ("root", "spine05", "pelvis"):
        return "hips"
    if b in ("spine04", "spine03"):
        return "spine"
    if b in ("spine02", "spine01", "breast", "clavicle", "shoulder01"):
        return "chest"
    if b.startswith("neck"):
        return "neck"
    return "head"


WEIGHTS = [dict() for _ in VERTS]
for name, pairs in json.load(open(os.path.join(MH, "default_weights.mhw")))["weights"].items():
    for i, w in pairs:
        b = mybone(name)
        WEIGHTS[i][b] = WEIGHTS[i].get(b, 0.0) + w
for i, d in enumerate(WEIGHTS):
    t = sum(d.values())
    WEIGHTS[i] = {k: v / t for k, v in d.items() if v / t > 0.02} if t else {"head": 1.0}

# ---------------------------------------------------------------- pose

PARENT = {"hips": None, "spine": "hips", "chest": "spine", "neck": "chest", "head": "neck"}
for s in (".L", ".R"):
    PARENT.update({"upperarm" + s: "chest", "forearm" + s: "upperarm" + s, "hand" + s: "forearm" + s,
                   "curl1" + s: "hand" + s, "curl2" + s: "curl1" + s,
                   "thigh" + s: "hips", "shin" + s: "thigh" + s, "foot" + s: "shin" + s})

REST = {"hips": mh_head("spine05"), "spine": mh_head("spine04"), "chest": mh_head("spine02"),
        "neck": mh_head("neck01"), "head": mh_head("head")}
for s in (".L", ".R"):
    REST.update({"upperarm" + s: mh_head("upperarm01" + s), "forearm" + s: mh_head("lowerarm01" + s),
                 "hand" + s: mh_head("wrist" + s), "curl1" + s: mh_head("finger3-1" + s),
                 "curl2" + s: mh_head("finger3-2" + s), "thigh" + s: mh_head("upperleg01" + s),
                 "shin" + s: mh_head("lowerleg01" + s), "foot" + s: mh_head("foot" + s)})

POSE = {}  # bone -> (rotation, posed head)


def place(b):
    p = PARENT[b]
    return V((0, 0.2, 0.135)) if p is None else POSE[p][1] + POSE[p][0] @ (REST[b] - REST[p])


def aim(b, rest_end, target_dir):
    base = POSE[PARENT[b]][0] if PARENT[b] else Matrix.Identity(3)
    cur = base @ (rest_end - REST[b]).normalized()
    POSE[b] = (cur.rotation_difference(V(target_dir).normalized()).to_matrix() @ base, place(b))


def lean(deg):
    a = math.radians(deg)
    return (0, -math.sin(a), math.cos(a))


aim("hips", REST["spine"], lean(40))
aim("spine", REST["chest"], lean(56))
aim("chest", REST["neck"], lean(63))
aim("neck", REST["head"], lean(38))
POSE["head"] = (Matrix.Rotation(math.radians(4), 3, "X"), place("head"))  # eyes up the field
ENDS = {}
for s, sign in ((".L", 1), (".R", -1)):
    # legs: thighs forward along the broom, shins tucked back onto the footrests
    aim("thigh" + s, REST["shin" + s], (0.27 * sign, -0.72, -0.64))
    aim("shin" + s, REST["foot" + s], (-0.07 * sign, 0.86, -0.5))
    aim("foot" + s, mh_tail("foot" + s), (0.06 * sign, -0.62, -0.78))
    ENDS["ankle" + s] = POSE["foot" + s][1]
    # arms: two-bone IK onto the handle
    grip = V((0.045 * sign, -0.39 + 0.045 * sign, 0.1))
    hand_dir = V((-0.75 * sign, -0.55, -0.35)).normalized()
    wrist = grip - hand_dir * 0.07
    shoulder = place("upperarm" + s)
    a = (REST["forearm" + s] - REST["upperarm" + s]).length
    b = (REST["hand" + s] - REST["forearm" + s]).length
    to = wrist - shoulder
    d = min(to.length, a + b - 0.004)
    axis = to.normalized()
    x = (a * a - b * b + d * d) / (2 * d)
    hint = V((0.8 * sign, 0.5, -0.45))
    bend = (hint - axis * hint.dot(axis)).normalized()
    elbow = shoulder + axis * x + bend * math.sqrt(max(a * a - x * x, 0))
    aim("upperarm" + s, REST["forearm" + s], elbow - shoulder)
    aim("forearm" + s, REST["hand" + s], shoulder + axis * d - elbow)
    # hand: match both the finger direction and the knuckle line (index forward, pinky back)
    rd = (mh_head("finger3-1" + s) - REST["hand" + s]).normalized()
    ra = mh_head("finger5-1" + s) - mh_head("finger2-1" + s)
    ra = (ra - rd * ra.dot(rd)).normalized()
    ta = V((0, 1, 0)) - hand_dir * hand_dir.y
    ta.normalize()
    rest_m = Matrix((rd, ra, rd.cross(ra))).transposed()
    tgt_m = Matrix((hand_dir, ta, hand_dir.cross(ta))).transposed()
    POSE["hand" + s] = (tgt_m @ rest_m.transposed(), place("hand" + s))
    curl_axis = hand_dir.cross(V((0, 0, -1))).normalized()
    for name, deg in (("curl1", 70), ("curl2", 85)):
        base = POSE[PARENT[name + s]][0]
        POSE[name + s] = (Matrix.Rotation(math.radians(deg), 3, curl_axis) @ base, place(name + s))


def skin(point, weights):
    out = V()
    for b, w in weights.items():
        r, head = POSE[b]
        out += (head + r @ (point - REST[b])) * w
    return out / sum(weights.values())


# ---------------------------------------------------------------- costume (in rest space, so it stays skinned)

def dominant(i):
    return max(WEIGHTS[i], key=WEIGHTS[i].get)


def along(i, a, b):
    p, q = REST[a], REST[b]
    return (VERTS[i] - p).dot(q - p) / (q - p).length_squared


def region(i):
    b = dominant(i)
    s = b[-2:] if "." in b else ""
    k = b.split(".")[0]
    if k in ("head", "neck"):
        return "house_a" if k == "neck" and VERTS[i].z < REST["neck"].z + 0.035 else "skin"
    if k in ("chest", "spine", "upperarm"):
        return "house_a"
    if k == "forearm":
        return "vambrace" if along(i, "forearm" + s, "hand" + s) > 0.2 else "house_a"
    if k in ("hand", "curl1", "curl2"):
        return "glove"
    if k in ("hips", "thigh"):
        return "trousers"
    if k == "shin":
        return "boot" if along(i, "shin" + s, "foot" + s) > 0.07 else "trousers"
    return "boot"


THICK = {"skin": 0.0, "house_a": 0.016, "trousers": 0.008, "vambrace": 0.014, "glove": 0.003, "boot": 0.007}
REG = [region(i) for i in range(NBODY)]

NB = [set() for _ in range(NBODY)]
for _, f, _u in BODY:
    for k in range(len(f)):
        NB[f[k]].add(f[k - 1])
        NB[f[k - 1]].add(f[k])


def normals(pos):
    n = [V() for _ in range(NBODY)]
    for _, f, _u in BODY:
        fn = V()
        for k in range(len(f)):
            fn += pos[f[k - 1]].cross(pos[f[k]])
        for i in f:
            n[i] += fn
    return [v.normalized() for v in n]


def dressed():
    pos = [v.copy() for v in VERTS[:NBODY]]
    for regions, rounds in ((("house_a",), 8), (("boot",), 24), (("trousers", "vambrace"), 3)):
        for _ in range(rounds):
            new = {i: pos[i].lerp(sum((pos[j] for j in NB[i]), V()) / len(NB[i]), 0.6)
                   for i in range(NBODY) if REG[i] in regions and NB[i]}
            for i, p in new.items():
                pos[i] = p
    n = normals(pos)
    return [p + n[i] * THICK[REG[i]] for i, p in enumerate(pos)], n


CLOTHED, NORMALS = dressed()


class Mesh:
    def __init__(self):
        self.verts, self.faces, self.mats, self.uvs, self.weights, self.colors = [], [], [], [], [], []

    def add(self, points, faces, mat, weights, uvs=None, colors=None):
        base = len(self.verts)
        self.verts += points
        self.weights += weights
        self.colors += colors or [1.0] * len(points)
        for k, f in enumerate(faces):
            self.faces.append([base + i for i in f])
            self.mats.append(mat)
            self.uvs.append(uvs[k] if uvs else [(0, 0)] * len(f))

    def build(self, name, arm, materials, with_colors=False):
        me = bpy.data.meshes.new(name)
        me.from_pydata(self.verts, [], self.faces)
        names = sorted(set(self.mats))
        for n in names:
            me.materials.append(materials[n])
        uv = me.uv_layers.new(name="UVMap")
        li = 0
        for poly, mat, fuv in zip(me.polygons, self.mats, self.uvs):
            poly.material_index = names.index(mat)
            poly.use_smooth = True
            for t in fuv:
                uv.data[li].uv = t
                li += 1
        if with_colors:
            col = me.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
            for i, c in enumerate(self.colors):
                col.data[i].color = (c, c, c, 1)
            me.color_attributes.active_color_index = 0
        ob = bpy.data.objects.new(name, me)
        bpy.context.collection.objects.link(ob)
        groups = {b: ob.vertex_groups.new(name=b) for b in PARENT}
        for i, w in enumerate(self.weights):
            for b, x in w.items():
                groups[b].add([i], x, "REPLACE")
        ob.parent = arm
        ob.modifiers.new("Armature", "ARMATURE").object = arm
        return ob


def patch(mesh, pick, mat, lift, base=None):
    """Copy the clothed surface where pick(i) holds and push it outward: armour layers that stay skinned."""
    base = base or CLOTHED
    faces = [f for f in BODY if all(pick(i) for i in f[1])]
    used = sorted({i for f in faces for i in f[1]})
    remap = {o: n for n, o in enumerate(used)}
    mesh.add([skin(base[i] + NORMALS[i] * lift, WEIGHTS[i]) for i in used], [[remap[i] for i in f[1]] for f in faces],
             mat, [WEIGHTS[i] for i in used])


def ring(mesh, centre_pick, axis_a, axis_b, z_t, radius, mat, lift=0.012, seg=36):
    """Band fitted around a limb or the waist: take the outermost surface point per angle in a thin slice."""
    a, b = REST[axis_a], REST[axis_b]
    d = (b - a).normalized()
    c = a.lerp(b, z_t)
    side = d.orthogonal().normalized()
    other = d.cross(side)
    bins = [None] * seg
    for i in range(NBODY):
        if not centre_pick(i):
            continue
        r = CLOTHED[i] - c
        h = r.dot(d)
        if abs(h) > 0.035:
            continue
        r -= d * h
        k = int((math.atan2(r.dot(other), r.dot(side)) / math.tau) % 1.0 * seg)
        if bins[k] is None or r.length > bins[k][0]:
            bins[k] = (r.length, i)
    known = [(k, v) for k, v in enumerate(bins) if v]
    if len(known) < seg // 3:
        return
    for k in range(seg):
        if bins[k] is None:
            bins[k] = min(known, key=lambda kv: min(abs(kv[0] - k), seg - abs(kv[0] - k)))[1]
    rad = [(bins[k - 1][0] + bins[k][0] * 2 + bins[(k + 1) % seg][0]) / 4 + lift for k in range(seg)]
    pts, weights, faces = [], [], []
    for k in range(seg):
        ang = math.tau * (k + 0.5) / seg
        out = side * math.cos(ang) + other * math.sin(ang)
        w = WEIGHTS[bins[k][1]]
        for t in range(6):
            q = math.tau * t / 6
            pts.append(skin(c + out * (rad[k] + math.cos(q) * radius * 0.45) + d * math.sin(q) * radius, w))
            weights.append(w)
    for k in range(seg):
        for t in range(6):
            p, q = k * 6, ((k + 1) % seg) * 6
            faces.append((p + t, q + t, q + (t + 1) % 6, p + (t + 1) % 6))
    mesh.add(pts, faces, mat, weights)


def costume(mesh, uv_skin):
    kinds = {}
    for _, f, _t in BODY:
        regs = [REG[i] for i in f]
        kind = max(set(regs), key=regs.count)
        for i in f:
            kinds.setdefault(i, set()).add(kind)
    edge = [i for i, k in kinds.items() if {"skin", "house_a"} <= k and dominant(i) in ("neck", "chest", "head", "spine")]
    line = sum(VERTS[i].z for i in edge) / len(edge)
    for i in edge:
        CLOTHED[i] = V((CLOTHED[i].x, CLOTHED[i].y, line))
    groups = {}  # material -> faces; vertices are shared inside a group so it shades smoothly
    for _, f, t in BODY:
        regs = [REG[i] for i in f]
        mat = max(set(regs), key=regs.count)
        if all(dominant(i).startswith("foot") for i in f):
            continue
        if mat == "trousers":
            mat = "breeches"
        if mat == "vambrace":
            mat = "leather"
        groups.setdefault(mat, []).append((f, t))
    for mat, faces in groups.items():
        used = sorted({i for f, _ in faces for i in f})
        remap = {o: n for n, o in enumerate(used)}
        mesh.add([skin(CLOTHED[i], WEIGHTS[i]) for i in used], [[remap[i] for i in f] for f, _ in faces], mat,
                 [WEIGHTS[i] for i in used], [[UVS[j] for j in t] for _, t in faces])
    for s in (".L", ".R"):
        bm = bmesh.new()
        for i in range(NBODY):
            d = dominant(i)
            if d == "foot" + s or (d == "shin" + s and along(i, "shin" + s, "foot" + s) > 0.9):
                v = VERTS[i] + NORMALS[i] * 0.004
                v.z = max(v.z, REST["foot" + s].z - 0.07)
                bm.verts.new(skin(v, WEIGHTS[i]))
        bmesh.ops.convex_hull(bm, input=bm.verts)
        bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bm.verts.index_update()
        mesh.add([v.co.copy() for v in bm.verts], [[v.index for v in f.verts] for f in bm.faces], "boot",
                 [{"foot" + s: 1.0}] * len(bm.verts))
        bm.free()
    hips_z, neck_z = REST["spine"].z, REST["neck"].z
    chest_z = REST["chest"].z
    torso = lambda i: dominant(i) in ("hips", "spine", "chest")
    front = lambda i: VERTS[i].y < REST["chest"].y + 0.01
    patch(mesh, lambda i: torso(i) and front(i) and hips_z + 0.02 < VERTS[i].z < neck_z - 0.05 and abs(VERTS[i].x) < 0.03, "trim", 0.006)
    for s in (".L", ".R"):
        knee = REST["shin" + s]
        patch(mesh, lambda i, s=s, knee=knee: dominant(i) in ("thigh" + s, "shin" + s) and (VERTS[i] - knee).length < 0.08
              and VERTS[i].y < knee.y + 0.008, "leather_dark", 0.01)
        # moulded shin guard over the front of the boot
        patch(mesh, lambda i, s=s: dominant(i) == "shin" + s and 0.14 < along(i, "shin" + s, "foot" + s) < 0.78
              and VERTS[i].y < VERTS[i].y * 0 + REST["shin" + s].y - 0.005, "leather", 0.01)
        leg = lambda i, s=s: dominant(i) == "shin" + s
        ring(mesh, leg, "shin" + s, "foot" + s, 0.12, 0.009, "leather_dark")
    ring(mesh, torso, "hips", "spine", 0.75, 0.02, "leather_dark", 0.016)
    centre = sum((CLOTHED[i] for i in edge), V()) / len(edge)
    seg = 40  # a smooth oval just outside the outermost edge vertex in each direction
    bins = [None] * seg
    for i in edge:
        d = CLOTHED[i] - centre
        k = int((math.atan2(d.y, d.x) / math.tau) % 1.0 * seg)
        if bins[k] is None or math.hypot(d.x, d.y) > bins[k][0]:
            bins[k] = (math.hypot(d.x, d.y), i)
    for k in range(seg):
        if bins[k] is None:
            bins[k] = min((b for b in enumerate(bins) if b[1]), key=lambda b: min(abs(b[0] - k), seg - abs(b[0] - k)))[1]
    rad = [b[0] for b in bins]
    for _ in range(5):
        rad = [max(bins[k][0], (rad[k - 1] + 2 * rad[k] + rad[(k + 1) % seg]) / 4) for k in range(seg)]
    for _ in range(2):
        rad = [(rad[k - 1] + 2 * rad[k] + rad[(k + 1) % seg]) / 4 for k in range(seg)]
    for rise, thick, mat in ((0.0, 0.012, "house_a"), (0.014, 0.0045, "trim")):
        pts, weights = [], []
        for k in range(seg):
            ang = math.tau * (k + 0.5) / seg
            out = V((math.cos(ang), math.sin(ang), 0))
            w = WEIGHTS[bins[k][1]]
            for t in range(6):
                q = math.tau * t / 6
                p = V((centre.x, centre.y, line)) + out * (rad[k] + 0.006 + math.cos(q) * thick * 0.6) + V((0, 0, rise + math.sin(q) * thick))
                pts.append(skin(p, w))
                weights.append(w)
        mesh.add(pts, [[k * 6 + t, ((k + 1) % seg) * 6 + t, ((k + 1) % seg) * 6 + (t + 1) % 6, k * 6 + (t + 1) % 6]
                       for k in range(seg) for t in range(6)], mat, weights)
    hood = POSE["neck"][1] + V((0, 0.07, -0.015))
    nu, nv = 18, 8
    pts = []
    for j in range(nv + 1):
        v = j / nv
        for i in range(nu + 1):
            a = -1.9 + 3.8 * i / nu
            r = 0.095 * (1 - 0.55 * v * v)
            pts.append(hood + V((math.sin(a) * r * 1.2, math.cos(a) * r * 0.75 + 0.1 * v, 0.035 * (1 - v) + math.cos(a) * 0.018 - 0.085 * v)))
    faces = [(j * (nu + 1) + i, j * (nu + 1) + i + 1, (j + 1) * (nu + 1) + i + 1, (j + 1) * (nu + 1) + i)
             for j in range(nv) for i in range(nu)]
    mesh.add(pts, faces, "house_a", [{"chest": 1.0}] * len(pts))


def drape_robe(body_points):
    """A tailored, pleated robe: follows the rider's back, then streams out above the brush."""
    nu, nv = 40, 40
    neck = POSE["neck"][1]
    y0, y1 = neck.y + 0.055, 0.86

    def surface(y):  # highest point of rider or broom near this station
        near = [p.z for p in body_points if abs(p.y - y) < 0.045 and abs(p.x) < 0.15]
        return min(max(near) if near else 0.0, neck.z - 0.01)  # never ride up over the head

    spine, level = [], surface(y0)
    for j in range(nv + 1):
        y = y0 + (y1 - y0) * j / nv
        level = max(surface(y) if y < neck.y + 0.75 else 0.0, level - 0.42 * (y1 - y0) / nv)
        spine.append((y, level + 0.028))
    for _ in range(6):  # ease the profile without letting it sink into the back
        spine = [spine[0]] + [(spine[j][0], max(spine[j][1], (spine[j - 1][1] + spine[j + 1][1]) / 2))
                              for j in range(1, nv)] + [spine[-1]]
    pts = []
    for j in range(nv + 1):
        v = j / nv
        y, z = spine[j]
        half = 0.19 + 0.1 * min(v * 2.6, 1.0) + 0.1 * v
        droop = 0.14 + 0.2 * math.sin(math.pi * min(v * 1.15, 1.0))
        for i in range(nu + 1):
            u = i / nu * 2 - 1
            fold = math.sin(u * math.pi * 4.5) * 0.032 * min(v * 2.2, 1.0)
            wave = math.sin(v * 9.0 + u * 2.2) * 0.03 * v * v
            hem = -0.07 * v ** 6 * abs(math.sin(u * math.pi * 1.5))
            pts.append(V((u * half, y + hem, z - droop * abs(u) ** 2.2 + fold + wave)))
    faces = [(j * (nu + 1) + i, j * (nu + 1) + i + 1, (j + 1) * (nu + 1) + i + 1, (j + 1) * (nu + 1) + i)
             for j in range(nv) for i in range(nu)]
    return pts, faces, nu, nv


# ---------------------------------------------------------------- materials and export

def image(path, size):
    img = bpy.data.images.load(path)
    if img.size[0] > size:
        img.scale(size, size)
        img.pack()
    return img


def textured(name, path, size, alpha=False):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nodes = m.node_tree.nodes
    bsdf = nodes["Principled BSDF"]
    tex = nodes.new("ShaderNodeTexImage")
    tex.image = image(path, size)
    m.node_tree.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    if alpha:
        m.node_tree.links.new(tex.outputs["Alpha"], bsdf.inputs["Alpha"])
    bsdf.inputs["Roughness"].default_value = 0.6
    return m


def plain(name, rgb):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    m.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = rgb + (1,)
    return m


def first_png(folder):
    files = sorted(f for f in os.listdir(folder) if f.endswith(".png") and "normal" not in f and "bump" not in f)
    return os.path.join(folder, files[0])


def fit(path, verts):
    """Apply the .mhclo fitting that ties each proxy vertex to three body vertices plus a scaled offset."""
    scale, refs, reading = [1.0, 1.0, 1.0], [], False
    for line in open(path, encoding="utf-8", errors="ignore"):
        p = line.split()
        if not p or p[0].startswith("#"):
            continue
        if p[0] in ("x_scale", "y_scale", "z_scale"):
            k = "xyz".index(p[0][0])
            d = VERTS[int(p[1])] - VERTS[int(p[2])]
            scale[k] = abs((d.x, d.z, d.y)[k]) * 10 / float(p[3])
        elif p[0] == "verts":
            reading = True
        elif reading and p[0].isdigit():
            refs.append(p)
        elif reading:
            break
    if len(refs) != len(verts):
        return verts
    out = []
    for p in refs:
        if len(p) == 1:
            out.append(VERTS[int(p[0])].copy())
            continue
        i = [int(x) for x in p[:3]]
        w = [float(x) for x in p[3:6]]
        o = [float(p[6 + k]) * scale[k] for k in range(3)]
        out.append(VERTS[i[0]] * w[0] + VERTS[i[1]] * w[1] + VERTS[i[2]] * w[2] + conv(*o))
    return out


def add_proxy(mesh, folder, name, mat, drape=False):
    """Hair, eyes, brows and lashes: fitted to this body, riding the head; long hair follows the back."""
    path = os.path.join(PACK, folder, name, name + ".obj")
    verts, uvs, faces = read_obj(path)
    verts = fit(path[:-4] + ".mhclo", verts)
    weights = []
    for v in verts:
        k = max(0.0, min(1.0, (REST["head"].z - 0.01 - v.z) / 0.1)) if drape else 0.0
        weights.append({"head": 1.0 - k, "chest": k} if k > 0 else {"head": 1.0})
    mesh.add([skin(v, w) for v, w in zip(verts, weights)], [f[1] for f in faces], mat, weights,
             [[uvs[j] for j in f[2]] for f in faces])
    return verts


def scalp(mesh):
    """Solid hair-coloured skin above the hairline, so strand gaps never show a bald head."""
    eyes = fit(os.path.join(PACK, "eyes", "low-poly", "low-poly.mhclo"),
               read_obj(os.path.join(PACK, "eyes", "low-poly", "low-poly.obj"))[0])
    eye = sum(eyes, V()) / len(eyes)

    def covered(i):
        v = VERTS[i]
        back = v.y - eye.y  # positive towards the back of the head
        return dominant(i) == "head" and (v.z > eye.z + 0.068 or (back > 0.085 and v.z > eye.z - 0.005)
                                          or (back > 0.12 and v.z > eye.z - 0.05))

    patch(mesh, covered, "scalp", 0.0008, VERTS)


def rider():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    mats = {
        "skin": textured("skin", first_png(os.path.join(PACK, "skins", "young_caucasian_" + WORD)), 1024),
        "eye": textured("eyes", os.path.join(PACK, "eyes", "materials", "brown_eye.png"), 256, True),
        "brow": textured("brows", first_png(os.path.join(PACK, "eyebrows", "eyebrow001")), 256, True),
        "lash": textured("lashes", first_png(os.path.join(PACK, "eyelashes", "eyelashes01")), 256, True),
    }
    for k, hair in enumerate(HAIR):
        mats["hair%d" % k] = textured("hair%d" % k, first_png(os.path.join(PACK, "hair", hair)), 1024, True)
    for n, c in (("house_a", (0.3, 0.02, 0.02)), ("breeches", (0.11, 0.075, 0.05)), ("trim", (0.6, 0.4, 0.08)), ("leather", (0.1, 0.045, 0.02)),
                 ("leather_dark", (0.035, 0.018, 0.01)), ("trousers", (0.09, 0.06, 0.035)), ("glove", (0.05, 0.025, 0.012)),
                 ("boot", (0.03, 0.018, 0.012)), ("scalp", (0.025, 0.016, 0.01)), ("robe", (0.25, 0.02, 0.02)), ("lining", (0.5, 0.35, 0.08))):
        mats[n] = plain(n, c)
    arm = bpy.data.objects.new("rider", bpy.data.armatures.new("rider"))
    bpy.context.collection.objects.link(arm)
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="EDIT")
    for b in PARENT:
        eb = arm.data.edit_bones.new(b)
        eb.head = POSE[b][1]
        eb.tail = eb.head + V((0, 0, 0.08))  # upright rest axes: rotations in Godot read in model space
        if PARENT[b]:
            eb.parent = arm.data.edit_bones[PARENT[b]]
    bpy.ops.object.mode_set(mode="OBJECT")
    mesh = Mesh()
    costume(mesh, True)
    add_proxy(mesh, "eyes", "low-poly", "eye")
    add_proxy(mesh, "eyebrows", "eyebrow001", "brow")
    add_proxy(mesh, "eyelashes", "eyelashes01", "lash")
    scalp(mesh)
    for k, hair in enumerate(HAIR):
        style = Mesh()
        add_proxy(style, "hair", hair, "hair%d" % k, True)
        style.build("Hair%d" % k, arm, mats)
    block_v, block_f = [v.copy() for v in mesh.verts], [list(f) for f in mesh.faces]
    rows = [(-0.6, 0.04), (0.0, 0.05), (0.34, 0.055), (0.46, 0.11), (0.66, 0.105), (0.82, 0.05)]  # the broom
    base = len(block_v)
    for y, r in rows:
        block_v += [V((math.cos(math.tau * k / 12) * r, y, 0.022 + math.sin(math.tau * k / 12) * r)) for k in range(12)]
    block_f += [[base + j * 12 + k, base + j * 12 + (k + 1) % 12, base + (j + 1) * 12 + (k + 1) % 12, base + (j + 1) * 12 + k]
                for j in range(len(rows) - 1) for k in range(12)]
    pts, faces, nu, nv = drape_robe(block_v)
    robe = Mesh()
    weights = [{"chest": 1.0}] * len(pts)
    colors = [(i // (nu + 1)) / nv for i in range(len(pts))]  # flutter weight for the cloth shader
    uvs = [[((i % (nu + 1)) / nu, 1.0 - (i // (nu + 1)) / nv) for i in f] for f in faces]  # for the back number
    robe.add(pts, faces, "robe", weights, uvs, colors=colors)
    centre = POSE["chest"][1]
    edge = [j * (nu + 1) for j in range(nv + 1)] + [nv * (nu + 1) + i for i in range(1, nu + 1)] + \
           [j * (nu + 1) + nu for j in range(nv - 1, -1, -1)]
    band, bw, bf, bc = [], [], [], []
    for k, i in enumerate(edge):
        inward = (pts[len(pts) // 2 + nu // 2] - pts[i]).normalized()
        for off in (V((0, 0, 0)), inward * 0.05):
            band.append(pts[i] + off + (pts[i] - centre).normalized() * 0.006 + V((0, 0, 0.007)))
            bw.append({"chest": 1.0})
            bc.append(colors[i])
        if k:
            bf.append((2 * k - 2, 2 * k, 2 * k + 1, 2 * k - 1))
    robe.add(band, bf, "lining", bw, colors=bc)
    mesh.build("Body", arm, mats)
    robe.build("Robe", arm, mats, True)
    name = "rider_%s" % SEX
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(A.SRC, name + ".blend"), compress=True)
    bpy.ops.export_scene.gltf(filepath=os.path.join(A.OUT, name + ".glb"), export_format="GLB", export_yup=True)
    print("EXPORTED", name, len(mesh.faces) + len(robe.faces), "faces")


# ---------------------------------------------------------------- brooms

def broom(name, curve, radius, bristle_count, spread, length, sweep, fittings, wood, twist):
    g = A.Group("Broom")
    g.loft(curve, radius, wood, 14, 6)
    start = curve[-1][1] - 0.03  # where the brush is bound on
    g.ellipsoid(curve[0], (0.018, 0.025, 0.025), fittings, 12, 8, rot=(0.8, 0, 0))
    if twist:  # spiral grain inlay
        for phase in (0, math.pi):
            g.loft([(math.cos(phase + t * 20) * 0.028, -0.26 + t * 0.55, 0.04 - t * 0.02 + math.sin(phase + t * 20) * 0.028)
                    for t in [i / 30 for i in range(31)]], [0.004] * 31, fittings, 5, 1)
    for y0, n, z in ((-0.45, 6, 0.072), (0.16, 5, 0.022)):
        for i in range(n):
            g.torus(0.03, 0.006, "leather_dark", (0, y0 + i * 0.016, z), (math.pi / 2, 0, 0), 14, 5)
        for y in (y0 - 0.018, y0 + n * 0.016 + 0.004):  # engraved ferrules
            g.torus(0.032, 0.005, fittings, (0, y, z), (math.pi / 2, 0, 0), 20, 6)
    def brush(u):  # radius along the head: bound neck, full belly, tapered tip
        keys = [(0, 0.03), (0.16, 0.42), (0.45, 1.0), (0.75, 0.78), (1.0, 0.3)]
        for (a, ra), (b, rb) in zip(keys, keys[1:]):
            if u <= b:
                r = ra + (rb - ra) * (u - a) / (b - a)
                return r * spread if u > 0 else 0.03
        return 0.3 * spread

    g.loft([(0, start + length * u, 0.02 + sweep * u * u) for u in (0, 0.16, 0.45, 0.75, 0.93)],
           [max(0.028, brush(u) * 0.66) for u in (0, 0.16, 0.45, 0.75, 0.93)], "wood", 16, 4)
    for i in range(150):  # straight birch twigs lying flat over the core
        a = math.tau * i / 150 + random.uniform(-0.04, 0.04)
        q = random.uniform(0.62, 1.0)
        ln = length * random.uniform(0.86, 1.06)
        pts = []
        for u in (0, 0.16, 0.45, 0.75, 1.0):
            r = max(0.027, brush(u) * q)
            pts.append((math.cos(a) * r, start + ln * u, 0.02 + math.sin(a) * r + sweep * u * u))
        g.loft(pts, [0.008, 0.0085, 0.0085, 0.006, 0.0012], "bristle" if i % 3 else "wood", 5, 2, False)
    for y, r in ((start + 0.01, 0.036), (start + 0.04, 0.043), (start + 0.085, 0.062)):
        g.torus(r, 0.009, fittings if y > start + 0.06 else "leather_dark", (0, y, 0.02), (math.pi / 2, 0, 0), 28, 6)
    A.export(name, [g])


def brooms():
    broom("broom_0", [(0, -0.64, 0.17), (0, -0.57, 0.1), (0.006, -0.48, 0.072), (0, -0.37, 0.068), (-0.008, -0.1, 0.035),
                      (0, 0.15, 0.022), (0, 0.38, 0.02)],
          [0.008, 0.016, 0.022, 0.023, 0.03, 0.028, 0.034], 150, 0.105, 0.46, -0.01, "gold", "wood", False)
    broom("broom_1", [(0, -0.68, 0.1), (0, -0.58, 0.072), (0, -0.47, 0.066), (0, -0.37, 0.068), (0, -0.1, 0.032),
                      (0, 0.15, 0.022), (0, 0.34, 0.02)],
          [0.004, 0.015, 0.021, 0.023, 0.028, 0.026, 0.034], 150, 0.082, 0.52, 0.04, "steel", "wood_dark", False)
    broom("broom_2", [(0, -0.62, 0.11), (0, -0.56, 0.135), (-0.012, -0.48, 0.084), (0, -0.37, 0.068), (-0.012, -0.1, 0.034),
                      (0.006, 0.15, 0.022), (0, 0.4, 0.02)],
          [0.018, 0.015, 0.023, 0.024, 0.03, 0.028, 0.036], 150, 0.122, 0.43, -0.025, "gold", "wood_pale", True)


A.COLORS.update({"wood_dark": (0.03, 0.015, 0.01), "wood_pale": (0.35, 0.23, 0.12)})
rider()
if SEX == "m":
    brooms()
print("RIDERS DONE")
