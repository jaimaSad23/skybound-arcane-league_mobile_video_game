"""Billboard sprites: two conifers from CC0 Poly Haven models and a seated crowd made from the riders.
Usage: blender --background --factory-startup --python tools/gen_sprites.py -- <dir with tree/<asset>/<asset>.blend>"""
import math
import os
import sys

import bpy
import numpy as np
from mathutils import Vector

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TEX = os.path.join(ROOT, "assets", "textures")
DL = sys.argv[sys.argv.index("--") + 1]


def bounds(objs):
    pts = [o.matrix_world @ Vector(c) for o in objs for c in o.bound_box]
    return Vector(map(min, zip(*pts))), Vector(map(max, zip(*pts)))


def studio(path, width, height, ortho, centre, sun=3.0):
    sc = bpy.context.scene
    cam = bpy.data.objects.new("C", bpy.data.cameras.new("C"))
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = ortho
    cam.location = (centre.x, centre.y - 40, centre.z)
    cam.rotation_euler = (math.pi / 2, 0, 0)
    sc.collection.objects.link(cam)
    sc.camera = cam
    for energy, rot in ((sun, (0.85, 0.0, 0.75)), (1.0, (1.2, 0.0, -1.2))):
        light = bpy.data.objects.new("S", bpy.data.lights.new("S", "SUN"))
        light.data.energy = energy
        light.data.color = (1.0, 0.9, 0.76)
        light.rotation_euler = rot
        sc.collection.objects.link(light)
    world = bpy.data.worlds.new("W")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.45, 0.55, 0.75, 1)
    world.node_tree.nodes["Background"].inputs[1].default_value = 0.65
    sc.world = world
    sc.render.engine = "CYCLES"
    sc.cycles.samples = 20
    sc.cycles.transparent_max_bounces = 64
    sc.render.film_transparent = True
    sc.view_settings.view_transform = "Standard"
    sc.render.resolution_x, sc.render.resolution_y = width, height
    sc.render.image_settings.color_mode = "RGBA"
    sc.render.filepath = path
    bpy.ops.render.render(write_still=True)


def tree(asset, out):
    bpy.ops.wm.open_mainfile(filepath=os.path.join(DL, asset, asset + ".blend"))
    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH" and not o.hide_render]
    # keep the single largest specimen (the files hold several variants side by side)
    best = max(meshes, key=lambda o: o.dimensions.z * max(o.dimensions.x, 0.01))
    for o in list(bpy.context.scene.objects):
        if o is not best and o.type in ("MESH", "CAMERA", "LIGHT"):
            o.hide_render = True
    for c in bpy.data.collections:
        c.hide_render = False
    lo, hi = bounds([best])
    h = hi.z - lo.z
    studio(os.path.join(TEX, out), 384, 768, h * 1.02, Vector(((lo.x + hi.x) / 2, (lo.y + hi.y) / 2, (lo.z + hi.z) / 2)), 3.6)
    print("SPRITE", out, best.name, [round(d, 2) for d in best.dimensions])


def crowd():
    tmp = []
    for i in range(4):
        bpy.ops.wm.read_factory_settings(use_empty=True)
        bpy.ops.import_scene.gltf(filepath=os.path.join(ROOT, "assets", "rider_%d.glb" % i))
        for m in bpy.data.materials:
            key = m.name.split(".")[0]
            if key in ("house_a", "robe", "lining", "trim", "leather") and m.node_tree:
                bsdf = m.node_tree.nodes.get("Principled BSDF")
                if bsdf:
                    for link in list(bsdf.inputs["Base Color"].links):
                        m.node_tree.links.remove(link)
                    v = {"trim": 0.25, "leather": 0.05}.get(key, 0.55)
                    bsdf.inputs["Base Color"].default_value = (v, v, v, 1)
        for o in bpy.context.scene.objects:  # spectators sit: stop at the knees
            if o.type == "ARMATURE":
                o.rotation_euler.z = [0.12, -0.2, 0.25, -0.08][i]
                if i % 2:  # half the crowd is cheering
                    for bone, angle in (("upperarm.R", -2.2), ("forearm.R", -0.4), ("upperarm.L", -2.0 if i == 3 else -0.3)):
                        pb = o.pose.bones[bone]
                        pb.rotation_mode = "XYZ"
                        pb.rotation_euler.x = angle
        path = os.path.join(DL, "crowd%d.png" % i)
        studio(path, 256, 384, 1.2, Vector((0, 0, 0.42)), 3.2)
        tmp.append(path)
    atlas = np.zeros((384, 1024, 4), dtype=np.float32)
    for i, path in enumerate(tmp):
        img = bpy.data.images.load(path)
        px = np.empty(256 * 384 * 4, dtype=np.float32)
        img.pixels.foreach_get(px)
        atlas[:, i * 256:(i + 1) * 256] = px.reshape(384, 256, 4)
    out = bpy.data.images.new("atlas", 1024, 384, alpha=True)
    out.pixels.foreach_set(atlas.ravel())
    out.filepath_raw = os.path.join(TEX, "crowd.png")
    out.file_format = "PNG"
    out.save()


tree("fir_sapling_medium", "tree.png")
tree("pine_sapling_small", "tree2.png")
crowd()
print("SPRITES DONE")
