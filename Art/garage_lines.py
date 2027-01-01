"""Line drawings of the car for the framed plan and the neon of the workshop, traced from the model itself.

blender -b --factory-startup -P Art/garage_lines.py      then: swift Art/garage_prints.swift
"""

import json, math, os
import bpy
import numpy as np
from mathutils import Matrix, Vector

WORK = ".build/garage/"
os.makedirs(WORK, exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.wm.usd_import(filepath=os.path.abspath("Art/Golf.usdz"))
HIDDEN = ("Cube", "Three", "Cabin", "Dash", "Rack", "Aerial", "Badge", "Street", "Text", "Roundel", "Plate", "Underbody", "Exhaust", "Spoiler")
for o in list(bpy.data.objects):
    root = o.name if o.type != "MESH" or not o.parent else o.parent.name
    # one wheel design, copied from the front axle to the rear one
    wheel = root.startswith("WheelPart")
    other = wheel and ("_" in root[10:] or "Alt" in root or "Label" in root or (o.matrix_world @ Vector(o.bound_box[0])).y > 0)
    if o.type == "MESH" and (root.startswith(HIDDEN) or o.name.startswith(HIDDEN) or other):
        bpy.data.objects.remove(o)
    elif o.type == "MESH" and wheel:
        twin = o.copy()
        twin.matrix_world = Matrix.Translation((0, 2.511, 0)) @ o.matrix_world
        bpy.context.collection.objects.link(twin)

# the direction of each surface as a colour: the lines are drawn where it jumps
m = bpy.data.materials.new("Trace")
m.use_nodes = True
t = m.node_tree
t.nodes.clear()
geo, out, emit = (t.nodes.new(k) for k in ("ShaderNodeNewGeometry", "ShaderNodeOutputMaterial", "ShaderNodeEmission"))
t.links.new(geo.outputs["Normal"], emit.inputs[0])
t.links.new(emit.outputs[0], out.inputs[0])
for o in bpy.data.objects:
    if o.type == "MESH":
        o.data.materials.clear()
        o.data.materials.append(m)

sc = bpy.context.scene
sc.render.engine = "CYCLES"
sc.cycles.samples = 1
sc.cycles.use_denoising = False
sc.cycles.pixel_filter_type = "BOX"
sc.cycles.filter_width = 0.01
sc.render.film_transparent = True
sc.view_settings.view_transform = "Raw"
sc.render.image_settings.file_format = "OPEN_EXR"
sc.render.image_settings.color_depth = "32"
cam = bpy.data.objects.new("Eye", bpy.data.cameras.new("Eye"))
bpy.context.collection.objects.link(cam)
cam.data.type = "ORTHO"
sc.camera = cam
DOT = 0.0016  # metres per pixel

for name, eye, up, wide, high in (("side", (9, 0, 0.72), "Y", 4.4, 1.7), ("front", (0, -9, 0.72), "Y", 2.1, 1.7), ("rear", (0, 9, 0.72), "Y", 2.1, 1.7), ("top", (0, 0, 9), "X", 4.4, 2.1)):
    cam.location = eye
    look = Vector((0, 0, 0 if name == "top" else 0.72)) - Vector(eye)
    cam.rotation_euler = (0, 0, math.pi / 2) if name == "top" else look.to_track_quat("-Z", "Y").to_euler()
    w, h = int(wide / DOT) // 2 * 2, int(high / DOT) // 2 * 2
    sc.render.resolution_x, sc.render.resolution_y = w, h
    cam.data.ortho_scale = wide
    sc.render.filepath = os.path.abspath(WORK + f"trace-{name}.exr")
    bpy.ops.render.render(write_still=True)
    image = bpy.data.images.load(sc.render.filepath)
    a = np.empty(w * h * 4, np.float32)
    image.pixels.foreach_get(a)
    a = a.reshape(h, w, 4)
    solid = a[:, :, 3] > 0.5
    n = a[:, :, :3] * solid[:, :, None]
    def jump(v, k):
        """Largest difference with the neighbours k pixels away."""
        d = np.zeros(v.shape[:2], np.float32)
        for dy, dx in ((0, k), (k, 0), (k, k), (k, -k)):
            r = np.roll(v, (dy, dx), (0, 1))
            d = np.maximum(d, np.abs(v - r).max(axis=2))
        return d
    ink = np.clip((jump(n, 1) - 0.30) / 0.4, 0, 1)
    rim = jump(solid[:, :, None].astype(np.float32), 1)
    rim = np.maximum.reduce([np.roll(rim, (i, j), (0, 1)) for i in (-1, 0, 1) for j in (-1, 0, 1)])
    ink = np.maximum(ink, rim)
    full = np.ones((h, w, 4), np.float32)
    full[:, :, :3] = ink[:, :, None]
    drawn = bpy.data.images.new("ink", w, h)
    drawn.pixels.foreach_set(full.ravel())
    drawn.file_format = "PNG"
    drawn.filepath_raw = os.path.abspath(WORK + f"line-{name}.png")
    drawn.save()
    if name == "side":  # upper silhouette, nose on the left as on the picture: [z, y] in metres
        top = [(float((x + 0.5) * DOT - wide / 2), float(np.nonzero(solid[:, x])[0].max() * DOT - high / 2 + 0.72)) for x in range(0, w, 12) if solid[:, x].any()]
        low = [(float((x + 0.5) * DOT - wide / 2), float(np.nonzero(solid[:, x])[0].min() * DOT - high / 2 + 0.72)) for x in range(0, w, 12) if solid[:, x].any()]
        json.dump(dict(top=top, low=low), open(WORK + "outline.json", "w"))
        print("OUTLINE", [(round(a, 2), round(b, 2)) for a, b in top[::8]])
