"""The workshop around the car: materials, baked light and reflections. The furniture is in garage_set.py.

blender -b --factory-startup -P Art/garage.py -- model              atlases and working copy, then: swift Art/garage_scene.swift
blender -b --factory-startup -P Art/garage.py -- tiles              brick, concrete, planks and marks of the floor
blender -b --factory-startup -P Art/garage.py -- bake day Walls     one light map (day|night, Walls|Props|Ceiling|Floor)
blender -b --factory-startup -P Art/garage.py -- compose            colour times light, then: swift -O Art/garage_textures.swift
blender -b --factory-startup -P Art/garage.py -- panorama day       what the bodywork sees, then: reflections
`Art/garage.sh` runs everything in order. Coordinates are those of the app: metres, y up, nose of the car towards +z.
"""

import math, os, sys
import bmesh, bpy
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

sys.path.insert(0, os.path.abspath("Art"))
from garage_mesh import Part
from garage_set import DOOR, H, L, W, WAIST, WINDOWS, build_set, shell

ARGS = sys.argv[sys.argv.index("--") + 1 :]
OUT = "Sources/GolfApp/Resources/"
WORK = ".build/garage/"
os.makedirs(WORK, exist_ok=True)


def linear(hexa):
    c = [((hexa >> s) & 255) / 255 for s in (16, 8, 0)]
    return [v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4 for v in c]


# colour, roughness, metal, wear: how much the tone moves
LOOKS = dict(
    Oak=(0xA0744A, 0.42, 0, 0.30), Pine=(0xC49A66, 0.6, 0, 0.22), Beam=(0x7A5235, 0.7, 0, 0.30), Boards=(0xB48A5E, 0.7, 0, 0.25),
    Sage=(0x64786C, 0.35, 0, 0.10), SageDark=(0x3F5148, 0.4, 0, 0.12), Board=(0x35443D, 0.6, 0, 0.10), Red=(0xA8221A, 0.28, 0, 0.10), Navy=(0x27425F, 0.35, 0, 0.12),
    Amber=(0xD28F28, 0.45, 0, 0.08), Iron=(0x2B2E30, 0.42, 0.0, 0.20), Black=(0x141516, 0.5, 0, 0.05), Rubber=(0x1E1F20, 0.75, 0, 0.15), White=(0xE6E1D5, 0.35, 0, 0.04),
    Steel=(0x9DA1A2, 0.38, 1, 0.12), Chrome=(0xD6D8D8, 0.18, 1, 0.03), Alu=(0xC2C3C0, 0.48, 1, 0.12), Rim=(0xC4C7C9, 0.28, 1, 0.02), Gold=(0xB98A3C, 0.32, 1, 0.03), Brass=(0xC8A050, 0.30, 1, 0.12),
    Rust=(0x6B4630, 0.7, 0, 0.35), Card=(0xA88357, 0.85, 0, 0.12), Paper=(0xE8E0CD, 0.8, 0, 0.04), Rag=(0xB8B4A8, 0.95, 0, 0.18), Mat=(0x23302B, 0.85, 0, 0.08), Foam=(0x1B1C1D, 0.95, 0, 0.0),
    Leather=(0x8A4E2C, 0.5, 0, 0.18), Seat=(0x2A2C2F, 0.8, 0, 0.08), Cloth=(0x4A4E55, 0.95, 0, 0.20), Piping=(0x17181A, 0.7, 0, 0.0), Glass=(0xAEBDB9, 0.08, 0, 0.0), Terracotta=(0xA65F3E, 0.8, 0, 0.12),
    Leaf=(0x4F7A45, 0.5, 0, 0.25), Rug=(0x7E2E23, 0.95, 0, 0.15), RugIn=(0x8C3A2A, 0.95, 0, 0.18), Linen=(0xE4D4B4, 0.9, 0, 0.05), Lime=(0xD9D3C6, 0.9, 0, 0.04),
)
WOOD = dict(Oak=0.0, Pine=0.0, Beam=0.0, Boards=0.145)  # width of the boards, 0 for one piece


# ---------------------------------------------------------------- materials
def shader(name, color, rough=0.6, metal=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    t = m.node_tree
    p = next(n for n in t.nodes if n.type == "BSDF_PRINCIPLED")
    p.inputs["Base Color"].default_value = (*color, 1)
    p.inputs["Roughness"].default_value = rough
    p.inputs["Metallic"].default_value = metal
    return m, t, p


def node(t, kind, **values):
    n = t.nodes.new(kind)
    for k, v in values.items():
        setattr(n, k, v)
    return n


def span(t, source, a, b, c, d):
    r = node(t, "ShaderNodeMapRange")
    for k, v in zip(("From Min", "From Max", "To Min", "To Max"), (a, b, c, d)):
        r.inputs[k].default_value = v
    t.links.new(source, r.inputs["Value"])
    return r.outputs[0]


def product(t, a, b):
    m = node(t, "ShaderNodeMath", operation="MULTIPLY")
    t.links.new(a, m.inputs[0])
    t.links.new(b, m.inputs[1])
    return m.outputs[0]


def grain(t, where, scale, detail=5.0):
    place = node(t, "ShaderNodeMapping")
    place.inputs["Scale"].default_value = scale
    noise = node(t, "ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 1
    noise.inputs["Detail"].default_value = detail
    t.links.new(where, place.inputs[0])
    t.links.new(place.outputs[0], noise.inputs["Vector"])
    return noise.outputs[0]


def materials():
    out = {}
    for name, (hexa, rough, metal, wear) in LOOKS.items():
        color = linear(hexa)
        m, t, p = shader(name, color, rough, metal)
        out[name] = m
        if not wear:
            continue
        where = node(t, "ShaderNodeTexCoord").outputs["Object"]
        if name in WOOD:
            # grain along the longest side of each piece: one tone and one offset per island
            geo = node(t, "ShaderNodeNewGeometry")
            shift = node(t, "ShaderNodeVectorMath", operation="SCALE")
            shift.inputs[0].default_value = (37.0, 53.0, 71.0)
            t.links.new(geo.outputs["Random Per Island"], shift.inputs["Scale"])
            moved = node(t, "ShaderNodeVectorMath", operation="ADD")
            t.links.new(where, moved.inputs[0])
            t.links.new(shift.outputs[0], moved.inputs[1])
            where = moved.outputs[0]
            along = {"Boards": (2.0, 60, 60), "Beam": (38, 1.4, 38)}.get(name, (9, 1.1, 42))
            tone = product(t, span(t, grain(t, where, along, 7), 0.3, 0.7, 1 - wear, 1 + wear), span(t, geo.outputs["Random Per Island"], 0, 1, 0.80, 1.16))
            if WOOD[name]:
                split = node(t, "ShaderNodeSeparateXYZ")
                t.links.new(node(t, "ShaderNodeTexCoord").outputs["Object"], split.inputs[0])
                cell = node(t, "ShaderNodeMath", operation="DIVIDE")
                cell.inputs[1].default_value = WOOD[name]
                t.links.new(split.outputs[1], cell.inputs[0])
                index, inner = node(t, "ShaderNodeMath", operation="FLOOR"), node(t, "ShaderNodeMath", operation="FRACT")
                t.links.new(cell.outputs[0], index.inputs[0])
                t.links.new(cell.outputs[0], inner.inputs[0])
                chance = node(t, "ShaderNodeTexWhiteNoise", noise_dimensions="1D")
                t.links.new(index.outputs[0], chance.inputs["W"])
                tone = product(t, product(t, tone, span(t, chance.outputs["Value"], 0, 1, 0.75, 1.15)), span(t, inner.outputs[0], 0.03, 0.05, 0.25, 1))
        else:
            tone = product(t, span(t, grain(t, where, (2.3, 2.3, 2.3)), 0.3, 0.7, 1 - wear, 1 + wear * 0.6), span(t, grain(t, where, (31, 31, 31), 3), 0.35, 0.65, 1 - wear * 0.5, 1 + wear * 0.4))
            if name in ("Red", "Sage", "SageDark", "Navy", "Iron", "Black"):  # paint rubbed on the edges
                geo = node(t, "ShaderNodeNewGeometry")
                bevel = node(t, "ShaderNodeBevel", samples=6)
                bevel.inputs["Radius"].default_value = 0.004
                dot = node(t, "ShaderNodeVectorMath", operation="DOT_PRODUCT")
                t.links.new(geo.outputs["Normal"], dot.inputs[0])
                t.links.new(bevel.outputs[0], dot.inputs[1])
                tone = product(t, tone, span(t, dot.outputs["Value"], 0.90, 1.0, 1.35, 1.0))
            if metal:
                rough_map = span(t, grain(t, where, (17, 17, 17), 4), 0.3, 0.7, rough * 0.75, rough * 1.35)
                t.links.new(rough_map, p.inputs["Roughness"])
        mix = node(t, "ShaderNodeVectorMath", operation="SCALE")
        mix.inputs[0].default_value = color
        t.links.new(tone, mix.inputs["Scale"])
        t.links.new(mix.outputs[0], p.inputs["Base Color"])

    m, t, p = shader("Print", (1, 1, 1), 0.45)
    image = node(t, "ShaderNodeTexImage")
    image.image = bpy.data.images.load(os.path.abspath("Art/garage_prints.png"))
    where = node(t, "ShaderNodeUVMap", uv_map="UVMap")
    t.links.new(where.outputs[0], image.inputs[0])
    t.links.new(image.outputs[0], p.inputs["Base Color"])
    out["Print"] = m

    # mean colours of the surfaces painted by the shaders of the app: enough for the light they send back
    m, t, p = shader("Wall", linear(0xDED8CB), 0.9)
    split = node(t, "ShaderNodeSeparateXYZ")
    t.links.new(node(t, "ShaderNodeTexCoord").outputs["Object"], split.inputs[0])
    mix = node(t, "ShaderNodeMix", data_type="RGBA")
    mix.inputs["A"].default_value, mix.inputs["B"].default_value = (*linear(0x74867A), 1), (*linear(0xDED8CB), 1)
    t.links.new(span(t, split.outputs[2], WAIST, WAIST + 0.001, 0, 1), mix.inputs["Factor"])
    t.links.new(next(o for o in mix.outputs if o.type == "RGBA"), p.inputs["Base Color"])
    out["Wall"] = m
    out["Floor"] = shader("Floor", linear(0x9A968E), 0.45)[0]
    for name in ("Tube", "Task", "Neon", "Bulb", "Panes"):
        m = bpy.data.materials.new(name)
        m.use_nodes = True
        t = m.node_tree
        t.nodes.clear()
        e, o = t.nodes.new("ShaderNodeEmission"), t.nodes.new("ShaderNodeOutputMaterial")
        t.links.new(e.outputs[0], o.inputs[0])
        out[name] = m
    return out


def emit(mat, color, strength):
    e = next(n for n in mat.node_tree.nodes if n.type == "EMISSION")
    e.inputs[0].default_value = (*color, 1)
    e.inputs[1].default_value = strength


def lighting(mats, mode):
    """Day: end of the afternoon through the facade. Night: the lamps of the bench, the red tube, a little moon."""
    sc = bpy.context.scene
    sc.world = bpy.data.worlds.new("Sky")
    sc.world.use_nodes = True
    sky = next(n for n in sc.world.node_tree.nodes if n.type == "BACKGROUND")
    bpy.ops.object.light_add(type="SUN")
    sun = bpy.context.object
    if mode == "day":
        emit(mats["Tube"], (1.0, 0.95, 0.87), 75)
        emit(mats["Task"], (1.0, 0.80, 0.55), 26)
        emit(mats["Neon"], (1.0, 0.35, 0.16), 1.0)
        emit(mats["Bulb"], (1.0, 0.75, 0.45), 1.5)
        sky.inputs[0].default_value = (0.88, 0.94, 1.0, 1)
        sky.inputs[1].default_value = 14
        sun.data.energy, sun.data.angle, sun.data.color = 26, math.radians(0.9), (1.0, 0.76, 0.48)
        d = Vector((-0.60, -1.0, -0.46))  # blender axes: towards the nose is -y
        # the walls far from the windows: soft panels in the middle of the room, seen by nothing
        for place, turn, power in (((-1.2, 0, 1.9), 90, 190), ((1.2, 0, 1.9), -90, 190), ((0, -2.5, 1.9), 180, 170)):
            bpy.ops.object.light_add(type="AREA", location=place, rotation=(math.radians(90), 0, math.radians(turn)))
            fill = bpy.context.object
            fill.data.shape, fill.data.size, fill.data.size_y = "RECTANGLE", 7, 1.6
            fill.data.energy, fill.data.color = power, (1.0, 0.91, 0.78)
            fill.visible_camera = fill.visible_glossy = False
    else:
        emit(mats["Tube"], (1.0, 0.78, 0.55), 3)
        emit(mats["Task"], (1.0, 0.70, 0.42), 1200)
        emit(mats["Neon"], (1.0, 0.13, 0.035), 50)
        emit(mats["Bulb"], (1.0, 0.66, 0.38), 34)
        sky.inputs[0].default_value = (0.12, 0.22, 0.55, 1)
        sky.inputs[1].default_value = 3.5
        sun.data.energy, sun.data.angle, sun.data.color = 4, math.radians(1.5), (0.40, 0.58, 1.0)
        d = Vector((0.45, -1.0, -0.72))
    sun.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()


def car():
    before = set(bpy.data.objects)
    bpy.ops.wm.usd_import(filepath=os.path.abspath("Art/Golf.usdz"))
    hidden = ("Cube", "Wiper", "Six", "Mesh", "Aristo", "Three", "Cabin")
    for o in [o for o in bpy.data.objects if o not in before]:
        root = o.name if o.type != "MESH" or not o.parent else o.parent.name
        if o.type == "MESH" and (root.startswith(hidden) or o.name.startswith(hidden) or "TyreAlt" in root):
            bpy.data.objects.remove(o)


def cycles(samples):
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    prefs = bpy.context.preferences.addons["cycles"].preferences
    prefs.compute_device_type = "METAL"
    prefs.get_devices()
    for d in prefs.devices:
        d.use = d.type == "METAL"
    sc.cycles.device = "GPU"
    sc.cycles.samples = samples
    sc.cycles.max_bounces = 6
    sc.cycles.diffuse_bounces = 5
    sc.cycles.caustics_reflective = sc.cycles.caustics_refractive = False
    sc.cycles.sample_clamp_indirect = 4
    sc.cycles.use_denoising = True
    sc.view_settings.view_transform = "Standard"
    return sc


SIDES = ("NX", "PX", "NZ", "PZ")
ATLAS = {"Walls": ["Walls_NX", "Walls_PX", "Walls_NZ", "Walls_PZ"], "Props": ["Props_NX", "Props_PX", "Props_NZ", "Props_PZ"], "Ceiling": ["Ceiling"]}
SIZE = dict(Walls=2048, Props=8192, Ceiling=1024)
LIGHT = dict(Walls=2048, Props=2048, Ceiling=512)  # light is soft: a smaller picture is enough
# from where the sheen of the metal is seen, one place for each side
VIEWS = dict(NX=(5.0, 1.7, 2.0), PX=(-5.0, 1.7, 0.5), NZ=(2.6, 1.7, 5.0), PZ=(1.5, 1.8, -5.0))


def assemble():
    for o in list(bpy.data.objects):  # the cube and the lamp of an empty Blender
        bpy.data.objects.remove(o)
    mats = materials()
    objects = {n: p.build(mats) for n, p in build_set().items()}
    floor = Part("Floor")
    floor.quad((-W, 0, L), (W, 0, L), (W, 0, -L), (-W, 0, -L), "Floor")
    objects["Floor"] = floor.build(mats)
    objects["Shell"] = shell().build(mats)
    objects["Floor"].data.uv_layers[0].data.foreach_set("uv", [0, 0, 1, 0, 1, 1, 0, 1])
    objects["Panes"].hide_render = True
    return mats, objects


def split(objects):
    """Puts aside the faces that no lens will ever see. They still cast their shadow, but take no room in the picture nor in the app."""
    eyes = []
    for k in range(24):
        for far, y in ((8.6, 0.8), (8.6, 1.8), (7.0, 3.2), (4.2, 1.1), (3.0, 2.3)):
            t = math.tau * (k + 0.37 * y) / 24
            eyes.append(Vector((far * math.sin(t), far * math.cos(t), y)))
    names = [n for n in objects if n.startswith("Props")]
    trees = {n: BVHTree.FromPolygons([v.co for v in objects[n].data.vertices], [f.vertices for f in objects[n].data.polygons]) for n in names}
    for n in names:
        o, side = objects[n], n[-2:]
        axis, sign = (0 if side[1] == "X" else 1), {"NX": -1, "PX": 1, "NZ": 1, "PZ": -1}[side]
        # from beyond its own wall this side is folded, and so are the others for the lens that passed them
        views = [e for e in eyes if e[axis] * sign < (4.4 if axis == 0 else 6.2)]
        hidden = []
        for f in o.data.polygons:
            c = f.center
            spots = [c] + [c.lerp(o.data.vertices[v].co, 0.75) for v in f.vertices[:4]]
            seen = False
            for e in views:
                if f.normal.dot(e - c) <= 0:
                    continue
                for q in spots:
                    d = e - q
                    if trees[n].ray_cast(q + d.normalized() * 0.0015 + f.normal * 0.0008, d, d.length)[0] is None:
                        seen = True
                        break
                if seen:
                    break
            hidden.append(not seen)
        bpy.ops.object.select_all(action="DESELECT")
        o.select_set(True)
        bpy.context.view_layer.objects.active = o
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_mode(type="FACE")
        bpy.ops.mesh.select_all(action="DESELECT")
        bpy.ops.object.mode_set(mode="OBJECT")
        o.data.polygons.foreach_set("select", hidden)
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.separate(type="SELECTED")
        bpy.ops.object.mode_set(mode="OBJECT")
        rest = next(q for q in bpy.context.selected_objects if q != o)
        rest.name = "Rest_" + side
        print("HIDDEN", n, sum(hidden), "of", len(hidden))


def model():
    """Atlas coordinates, working copy, then the light geometry of the app."""
    mats, objects = assemble()
    split(objects)
    for names in ATLAS.values():
        for n in names:
            layers = objects[n].data.uv_layers
            layers[0].active_render = True
            layers.active = layers.new(name="Atlas")
        if names[0].startswith("Walls"):
            # one row of the picture for each wall, 7 mm to a dot: the shader finds the same place from the position
            for row, n in enumerate(names):
                mesh, along = objects[n].data, 1 if n[-1] == "X" else 0
                for loop in mesh.loops:
                    q = mesh.vertices[loop.vertex_index].co
                    mesh.uv_layers["Atlas"].data[loop.index].uv = (q[along] * (-1 if along else 1) / (2 * L) + 0.5, (row + min(max(q.z / H, 0.002), 0.998)) / 4)
            continue
        bpy.ops.object.select_all(action="DESELECT")
        for n in names:
            objects[n].select_set(True)
        bpy.context.view_layer.objects.active = objects[names[0]]
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_all(action="SELECT")
        bpy.ops.uv.smart_project(angle_limit=math.radians(66), island_margin=0.0, area_weight=0.3, correct_aspect=False, scale_to_bounds=False)
        bpy.ops.uv.select_all(action="SELECT")
        bpy.ops.uv.average_islands_scale()
        bpy.ops.object.mode_set(mode="OBJECT")
        # more dots for what is printed or small and bright, fewer for what is hidden behind the rest
        for n in names:
            mesh = objects[n].data
            slots = [m.name for m in mesh.materials]
            data = mesh.uv_layers["Atlas"].data
            for f in mesh.polygons:
                name = slots[f.material_index]
                k = {"Print": 2.0, "Chrome": 1.5, "Rubber": 0.7, "Boards": 0.8, "Beam": 0.8, "Seat": 0.7}.get(name, 1.0)
                for i in f.loop_indices:
                    data[i].uv = data[i].uv * k
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_all(action="SELECT")
        bpy.ops.uv.select_all(action="SELECT")
        bpy.ops.uv.pack_islands(rotate=True, scale=True, margin_method="FRACTION", margin=0.0009, shape_method="CONVEX")
        bpy.ops.object.mode_set(mode="OBJECT")
        dots = area = 0.0
        for n in names:
            mesh = objects[n].data
            mesh.calc_loop_triangles()
            area += sum(f.area for f in mesh.polygons)
            uv = mesh.uv_layers["Atlas"].data
            for t in mesh.loop_triangles:
                a, b, c = (uv[i].uv for i in t.loops)
                dots += abs((b - a).cross(c - a)) / 2
        print(f"ATLAS {names[0]} covers {dots:.2f} of the picture, {math.sqrt(area / max(dots, 1e-6)) / SIZE[names[0].split('_')[0]] * 1000:.1f} mm a dot, {area:.0f} m2")
    bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(WORK + "garage.blend"))
    for n in ("Floor", "Shell"):
        bpy.data.objects.remove(objects.pop(n))
    for o in [o for o in bpy.data.objects if o.name.startswith("Rest_")]:
        bpy.data.objects.remove(o)
    total = 0
    for o in objects.values():
        o.hide_render = False
        layers = o.data.uv_layers
        if "Atlas" in layers:
            layers.remove(layers["UVMap"])
        o.data.materials.clear()
        o.data.calc_loop_triangles()
        cut = o.modifiers.new("Triangles", "TRIANGULATE")
        cut.keep_custom_normals = True
        o.select_set(True)
        total += len(o.data.loop_triangles)
        print("SIZE", o.name, len(o.data.loop_triangles))
    print("SIZE all", total)
    bpy.ops.wm.usd_export(filepath=os.path.abspath(WORK + "Garage.usdz"), selected_objects_only=False, export_materials=False, export_normals=True)


# ---------------------------------------------------------------- light
def bake(target, name, size, kind, kinds, samples, views=None):
    """Bakes the objects into a float picture and returns its pixels. views: one eye for each object, for the reflections."""
    sc = cycles(samples)
    image = bpy.data.images.new(name, size[0], size[1], float_buffer=True, is_data=True)
    for m in {m for o in target for m in o.data.materials}:
        n = m.node_tree.nodes.new("ShaderNodeTexImage")
        n.image, n.name = image, "Target"
        m.node_tree.nodes.active = n
    sc.render.bake.view_from = "ACTIVE_CAMERA" if views else "ABOVE_SURFACE"
    if views and not sc.camera:
        sc.camera = bpy.data.objects.new("Eye", bpy.data.cameras.new("Eye"))
        bpy.context.collection.objects.link(sc.camera)
    for step, group in enumerate([[o] for o in target] if views else [target]):
        bpy.ops.object.select_all(action="DESELECT")
        for o in group:
            o.select_set(True)
        bpy.context.view_layer.objects.active = group[0]
        if views:
            x, y, z = views[step]
            sc.camera.location = (x, -z, y)
            bpy.context.view_layer.update()
        bpy.ops.object.bake(type=kind, pass_filter=kinds, margin=max(3, size[0] // 700), margin_type="EXTEND", use_clear=step == 0)
    for m in {m for o in target for m in o.data.materials}:
        for n in [n for n in m.node_tree.nodes if n.name.startswith("Target")]:
            m.node_tree.nodes.remove(n)
    data = np.empty(size[0] * size[1] * 4, np.float32)
    image.pixels.foreach_get(data)
    bpy.data.images.remove(image)
    return data.reshape(size[1], size[0], 4)[:, :, :3]


def picture(path):
    """Float pixels of an image file, first row at the bottom, colours as stored."""
    image = bpy.data.images.load(os.path.abspath(path))
    image.colorspace_settings.name = "Non-Color"
    w, h = image.size
    a = np.empty(w * h * 4, np.float32)
    image.pixels.foreach_get(a)
    bpy.data.images.remove(image)
    return a.reshape(h, w, 4)


def smooth(a):
    """Open Image Denoise, through the compositor."""
    sc = bpy.context.scene
    h, w = a.shape[:2]
    image = bpy.data.images.new("noisy", w, h, float_buffer=True, is_data=True)
    full = np.ones((h, w, 4), np.float32)
    full[:, :, :3] = a
    image.pixels.foreach_set(full.ravel())
    image.file_format = "OPEN_EXR"
    image.filepath_raw = os.path.abspath(WORK + "noisy.exr")
    image.save()
    tree = bpy.data.node_groups.new("Denoise", "CompositorNodeTree")
    tree.interface.new_socket("Image", in_out="OUTPUT", socket_type="NodeSocketColor")
    source, clean, out = tree.nodes.new("CompositorNodeImage"), tree.nodes.new("CompositorNodeDenoise"), tree.nodes.new("NodeGroupOutput")
    source.image = image
    tree.links.new(source.outputs[0], clean.inputs[0])
    tree.links.new(clean.outputs[0], out.inputs[0])
    sc.compositing_node_group = tree
    sc.render.use_compositing = True
    sc.render.engine = "BLENDER_WORKBENCH"
    if not sc.camera:
        sc.camera = bpy.data.objects.new("Eye", bpy.data.cameras.new("Eye"))
        bpy.context.collection.objects.link(sc.camera)
    sc.render.resolution_x, sc.render.resolution_y, sc.render.resolution_percentage = w, h, 100
    sc.render.image_settings.file_format = "OPEN_EXR"
    sc.render.filepath = os.path.abspath(WORK + "clean.exr")
    bpy.ops.render.render(write_still=True)
    bpy.data.images.remove(image)
    return picture(sc.render.filepath)[:, :, :3].copy()


def enlarge(a, k):
    """Bilinear, k times larger."""
    h, w = a.shape[:2]
    image = bpy.data.images.new("small", w, h, float_buffer=True, is_data=True)
    full = np.ones((h, w, 4), np.float32)
    full[:, :, :3] = a
    image.pixels.foreach_set(full.ravel())
    image.scale(w * k, h * k)
    flat = np.empty(w * k * h * k * 4, np.float32)
    image.pixels.foreach_get(flat)
    bpy.data.images.remove(image)
    return flat.reshape(h * k, w * k, 4)[:, :, :3]


def shoulder(a, knee=0.62, top=0.97):
    """Linear below the knee, never clipped above."""
    peak = a.max(axis=2, keepdims=True)
    over = np.maximum(peak - knee, 0)
    room = top - knee
    return a * np.where(peak > knee, (knee + room * over / (over + room)) / np.maximum(peak, 1e-6), 1)


EXPOSURE = {"day": 1.0, "night": 1.0}
RANGE = {"day": 2.6, "night": 1.3}  # light maps of the walls and the floor are divided by this, see GarageRoom.swift


def compose():
    """Ceiling: colour times light. Furniture: fine colour, soft light and sheen apart. Walls and floor: light alone, their matter is drawn by the app."""
    for mode in ("day", "night"):
        tag = mode.capitalize()
        for name in ATLAS:
            path = WORK + f"{mode}-{name}.npy"
            if not os.path.exists(path) or (len(ARGS) > 1 and name not in ARGS[1:]):
                continue
            light = smooth(np.load(path).astype(np.float32)) * EXPOSURE[mode]
            print("LIGHT", mode, name, np.percentile(light, [5, 25, 50, 75, 90, 99]).round(3))
            if name == "Walls":
                write(shoulder(light, 0.75 * RANGE[mode], RANGE[mode]) / RANGE[mode], f"Garage{name}{tag}")
                continue
            if name == "Props":
                write(shoulder(light, 3, 4) / 4, f"GarageProps{tag}")
                shine = smooth(np.minimum(np.load(WORK + f"{mode}-Props-sheen.npy").astype(np.float32), 6)) * EXPOSURE[mode]
                write(shoulder(shine), f"GarageSheen{tag}")
                continue
            color = np.load(WORK + f"{name}-color.npy").astype(np.float32)
            write(shoulder(color * enlarge(light, color.shape[0] // light.shape[0])), f"Garage{name}{tag}")
        path = WORK + f"{mode}-Floor.npy"
        if os.path.exists(path) and (len(ARGS) < 2 or "Floor" in ARGS):
            light = smooth(np.load(path)) * EXPOSURE[mode]
            # under the furniture: grey rather than black, so that the division stays precise once a side has stepped aside
            h, w = light.shape[:2]
            least = 0.32 * enlarge(light.reshape(h // 40, 40, w // 40, 40, 3).mean(axis=(1, 3)), 40)
            light = np.maximum(light, least)
            # what the furniture of each side leaves of the light, as a square root: the app divides by it
            free = [smooth(np.load(WORK + f"{mode}-Floor-{side}.npy")) * EXPOSURE[mode] for side in SIDES]
            kept = [light.mean(axis=2) / np.maximum(f.mean(axis=2), 1e-4) for f in free]
            # in a shadow, the tint of the light without it: divided, a dark tint would come back as a stain
            for f, k in zip(free, kept):
                shade = np.clip((0.95 - k) / 0.35, 0, 1)[:, :, None]
                light = light * (1 - shade) + f * k[:, :, None] * shade
            print("KEPT", mode, [float(np.percentile(k, 1).round(3)) for k in kept])
            kept = np.sqrt(np.clip(np.stack(kept, axis=2), 0, 1))
            write(kept[:, :, :3], f"GarageKept{tag}", encode=False, alpha=kept[:, :, 3])
            print("LIGHT", mode, "Floor", np.percentile(light, [5, 25, 50, 75, 90, 99]).round(3))
            write(shoulder(light, 0.75 * RANGE[mode], RANGE[mode]) / RANGE[mode], f"GarageFloor{tag}")
    if len(ARGS) < 2 or "Props" in ARGS:
        write(np.load(WORK + "Props-color.npy").astype(np.float32), "GaragePropsColor")
    if len(ARGS) < 2 or "Floor" in ARGS:
        d, n = (smooth(np.load(WORK + f"{m}-Shadow.npy")).mean(axis=2) for m in ("day", "night"))
        write(np.dstack([d, n, d]), "GarageShadow")


def write(a, name, encode=True, alpha=None):
    """PNG in the working folder: garage_textures.swift compresses it for the graphics chip."""
    a = np.clip(a, 0, 1)
    if encode:
        a = np.where(a <= 0.0031308, a * 12.92, 1.055 * a ** (1 / 2.4) - 0.055)
    h, w = a.shape[:2]
    image = bpy.data.images.new("out", w, h, alpha=alpha is not None)
    image.alpha_mode = "CHANNEL_PACKED"
    full = np.ones((h, w, 4), np.float32)
    full[:, :, :3] = a
    if alpha is not None:
        full[:, :, 3] = np.clip(alpha, 0, 1)
    image.pixels.foreach_set(full.ravel())
    image.file_format = "PNG"
    image.filepath_raw = os.path.abspath(WORK + name + ".png")
    image.save()
    bpy.data.images.remove(image)
    print("WROTE", name, w, h)


# ---------------------------------------------------------------- matter of the walls and the floor
def cloud(shape, cells, seed, octaves=6, gain=0.55):
    """Noise that repeats at the edges, 0 to 1. cells: size of the first grid."""
    rng = np.random.default_rng(seed)
    out, force, total = np.zeros(shape, np.float32), 1.0, 0.0
    for k in range(octaves):
        n = (cells[0] << k, cells[1] << k)
        if n[0] > shape[0] or n[1] > shape[1]:
            break
        g = rng.random(n, np.float32)
        y, x = np.arange(shape[0]) * n[0] / shape[0], np.arange(shape[1]) * n[1] / shape[1]
        i, j = y.astype(int), x.astype(int)
        u, v = y - i, x - j
        u, v = (u * u * (3 - 2 * u))[:, None], (v * v * (3 - 2 * v))[None, :]
        a, b = g[i][:, j], g[i][:, (j + 1) % n[1]]
        c, d = g[(i + 1) % n[0]][:, j], g[(i + 1) % n[0]][:, (j + 1) % n[1]]
        out += force * ((a * (1 - v) + b * v) * (1 - u) + (c * (1 - v) + d * v) * u)
        total += force
        force *= gain
    out /= total
    return (out - out.min()) / (out.max() - out.min())


def flat(a):
    """sRGB to linear."""
    return np.where(a <= 0.04045, a / 12.92, ((a + 0.055) / 1.055) ** 2.4)


def tiles():
    # brick: colour of the bare wall, and in alpha the relief left visible under the lime
    raw = flat(picture("Art/brick_diff.jpg")[:, :, :3])
    slope = picture("Art/brick_nor_gl.jpg")[:, :, :3] * 2 - 1
    lit = np.clip(slope[:, :, 1] * 0.55 - slope[:, :, 0] * 0.35 + slope[:, :, 2] * 0.75, 0, 1.3)
    grey = raw.mean(axis=2)
    joint = np.clip((grey - np.percentile(grey, 8)) / (np.percentile(grey, 70) - np.percentile(grey, 8)), 0, 1)
    relief = np.clip(lit / np.median(lit) * 0.78, 0, 1) * (0.90 + 0.10 * joint)
    half = lambda a: a.reshape(a.shape[0] // 2, 2, a.shape[1] // 2, 2, *a.shape[2:]).mean(axis=(1, 3))
    soft = raw * 0.75 + raw.mean(axis=(0, 1)) * 0.25
    write(half(soft * 1.5), "GarageBrick", alpha=half(relief))
    # concrete, greyed, with a slow noise in alpha that hides every repetition
    raw = flat(picture("Art/garage_diff.jpg")[:, :, :3])
    grey = raw.mean(axis=2, keepdims=True)
    warm = grey * 0.72 + raw * 0.28
    warm = warm / warm.mean(axis=(0, 1)) * np.array([0.262, 0.254, 0.240])
    gloss = picture("Art/garage_rough.jpg")[:, :, 0]
    warm *= (1 + (gloss / gloss.mean() - 1) * 0.5)[:, :, None]
    write(np.clip(warm, 0, 0.5) * 2, "GarageConcrete", alpha=cloud(raw.shape[:2], (4, 4), 3, 7))

    # planks over the pit: 0.92 m across, 5.5 m long
    h, w = 3072, 512
    y = np.arange(h) * 5.5 / h
    plank = 0.196
    k, inner = (y / plank).astype(int), y % plank
    rng = np.random.default_rng(5)
    tone = rng.uniform(0.72, 1.18, 64)[k]
    grainy = cloud((h, w), (384, 3), 9, 3)
    veins = cloud((h, w), (96, 2), 10, 4)
    wood = np.array(linear(0x8E6240))[None, None, :] * (tone[:, None] * (0.62 + 0.50 * grainy + 0.32 * veins))[:, :, None]
    gap = np.minimum(inner, plank - inner)
    wood *= np.clip((gap - 0.0015) / 0.004, 0.08, 1)[:, None, None]
    dirt = cloud((h, w), (12, 2), 11, 5)
    wood *= (1 - 0.55 * np.clip((dirt - 0.52) * 3.2, 0, 1))[:, :, None]
    x = np.arange(w) * 0.92 / w
    for side in (0.07, 0.85):  # screws
        d = np.hypot(x[None, :] - side, np.abs(np.abs(inner[:, None] - plank / 2) - 0.055))
        wood = np.where((d < 0.0055)[:, :, None], np.array([0.09, 0.085, 0.08]), wood)
    write(wood * 1.6, "GaragePit")

    # what years of work leave on the slab: 10.8 by 14 m
    h, w = 2048, 1536
    X, Z = np.meshgrid((np.arange(w) + 0.5) / w * 2 * W - W, (np.arange(h) + 0.5) / h * 2 * L - L)
    rng = np.random.default_rng(12)
    ink = np.zeros((h, w), np.float32)
    mist = cloud((h, w), (24, 18), 14, 6)
    # rubber, from the door to the bay
    for x0 in (-0.755, 0.755):
        for bend_, force, far in ((0.0, 0.30, 3.4), (0.16, 0.16, 1.4), (-0.10, 0.13, 0.2)):
            line = x0 + bend_ * np.clip(-Z - 2, 0, 5) ** 2 * 0.06
            d = np.abs(X - line)
            tread = 0.80 + 0.20 * (np.sin((X - line) * 210) > -0.3)
            ink += force * np.clip((0.092 - d) / 0.016, 0, 1) * tread * (Z < far) * np.clip((far - Z) / 1.2, 0, 1) * np.clip(mist * 2.4 - 0.55, 0, 1)
    # old drips, soaked in: a broken edge and an uneven heart, or they pass for the shadow of something missing
    crumbs = cloud((h, w), (150, 112), 15, 5)
    for cx, cz, r, force in ((-3.4, -1.7, 0.16, 0.42), (-3.2, -1.5, 0.07, 0.40), (-3.55, -3.1, 0.20, 0.30), (3.2, 4.2, 0.08, 0.30), (3.4, -2.6, 0.12, 0.28), (1.9, -4.9, 0.13, 0.24)):
        d = np.hypot(X - cx, Z - cz) + (mist - 0.5) * r * 2.4 + (crumbs - 0.5) * r * 2.2
        ink += force * np.clip((r - d) / (r * 0.9), 0, 1) * np.clip(crumbs * 2.2 - 0.35, 0, 1)
    for _ in range(14):
        cx, cz, r = rng.uniform(-4.6, 4.6), rng.uniform(-6, 6), rng.uniform(0.05, 0.11)
        if abs(cx) > 1.3 and not (cx < -1.2 and 0 < cz < 6):
            ink += 0.22 * np.clip(1 - np.abs(np.hypot(X - cx, Z - cz) - r) / 0.007, 0, 1) * np.clip(mist * 2 - 0.4, 0, 1)
    # walked paths are paler, corners keep their dust
    pale = np.clip(1 - np.abs(np.abs(X) - 2.5) / 1.4, 0, 1) * (0.4 + 0.6 * mist)
    edge = np.clip(1 - np.minimum(W - np.abs(X), L - np.abs(Z)) / 0.55, 0, 1) ** 2 * (0.5 + 0.5 * mist)
    write(np.dstack([np.clip(1 - ink, 0, 1) * (1 - 0.30 * edge), pale, mist]), "GarageMarks", encode=False)


if ARGS[0] == "model":
    model()

if ARGS[0] == "tiles":
    tiles()

if ARGS[0] == "compose":
    compose()

if ARGS[0] == "bake":
    mode, name = ARGS[1:3]
    count = int(ARGS[3]) if len(ARGS) > 3 else 96
    bpy.ops.wm.open_mainfile(filepath=os.path.abspath(WORK + "garage.blend"))
    mats = {m.name: m for m in bpy.data.materials}
    lighting(mats, mode)
    light = {"DIRECT", "INDIRECT"}
    if name == "Floor":
        # the rug leaves with its wall: the slab under it stays lit
        for mesh in (bpy.data.objects[n].data for n in ("Props_PX", "Rest_PX")):
            work = bmesh.new()
            work.from_mesh(mesh)
            rug = {i for i, m in enumerate(mesh.materials) if m.name.startswith("Rug")}
            bmesh.ops.delete(work, geom=[f for f in work.faces if f.material_index in rug], context="FACES")
            work.to_mesh(mesh)
            work.free()
        np.save(WORK + f"{mode}-Floor.npy", bake([bpy.data.objects["Floor"]], "Light", (1080, 1400), "DIFFUSE", light, count * 2))
        # the same without the furniture of each side: the slab forgets its shadow when it steps aside
        for side in SIDES:
            gone = [bpy.data.objects[n + side] for n in ("Props_", "Rest_")]
            for o in gone:
                o.hide_render = True
            np.save(WORK + f"{mode}-Floor-{side}.npy", bake([bpy.data.objects["Floor"]], "Light", (1080, 1400), "DIFFUSE", light, count * 2))
            for o in gone:
                o.hide_render = False
        near = Part("Near")
        near.quad((-2.4, 0.001, 3.6), (2.4, 0.001, 3.6), (2.4, 0.001, -3.6), (-2.4, 0.001, -3.6), "Floor")
        near = near.build(mats)
        near.data.uv_layers[0].data.foreach_set("uv", [0, 0, 1, 0, 1, 1, 0, 1])
        free = bake([near], "Free", (640, 960), "DIFFUSE", light, count * 2)
        car()
        np.save(WORK + f"{mode}-Shadow.npy", bake([near], "Shadow", (640, 960), "DIFFUSE", light, count * 3) / np.maximum(free, 1e-4))
    else:
        objects, size, soft = [bpy.data.objects[n] for n in ATLAS[name]], SIZE[name], LIGHT[name]
        if mode == "day" and name != "Walls":
            np.save(WORK + f"{name}-color.npy", bake(objects, "Color", (size, size), "DIFFUSE", {"COLOR"}, 8).astype(np.float16))
        np.save(WORK + f"{mode}-{name}.npy", bake(objects, "Light", (soft, soft), "DIFFUSE", light, count).astype(np.float16))
        if name == "Props":
            np.save(WORK + f"{mode}-{name}-sheen.npy", bake(objects, "Sheen", (soft, soft), "GLOSSY", light | {"COLOR"}, count, [VIEWS[n[-2:]] for n in ATLAS[name]]).astype(np.float16))

if ARGS[0] == "panorama":
    # what the bodywork sees, from the middle of the bay
    mode = ARGS[1]
    bpy.ops.wm.open_mainfile(filepath=os.path.abspath(WORK + "garage.blend"))
    lighting({m.name: m for m in bpy.data.materials}, mode)
    sc = cycles(160)
    data = bpy.data.cameras.new("Panorama")
    data.type = "PANO"
    data.panorama_type = "EQUIRECTANGULAR"
    cam = bpy.data.objects.new("Panorama", data)
    bpy.context.collection.objects.link(cam)
    cam.location = (0, 0, 1.0)
    cam.rotation_euler = (math.radians(90), 0, math.radians(90))  # SceneKit expects the nose in the first quarter
    sc.camera = cam
    sc.render.resolution_x, sc.render.resolution_y = 1024, 512
    sc.render.image_settings.file_format = "HDR"
    sc.render.filepath = os.path.abspath(WORK + mode + ".hdr")
    bpy.ops.render.render(write_still=True)

if ARGS[0] == "reflections":
    # same mean light whatever the furniture, so that the paint keeps its exposure
    for mode, name, mean in (("day", "Studio", float(ARGS[1])), ("night", "GarageNight", float(ARGS[2]))):
        a = picture(WORK + mode + ".hdr")
        h, w = a.shape[:2]
        weight = np.cos((np.arange(h) + 0.5) / h * np.pi - np.pi / 2)[:, None, None]
        if mode == "day":  # deeper shades between the lamps, and a white close to neutral: the paint keeps its colour
            tone = (a[:, :, :3] * weight).sum((0, 1))
            a[:, :, :3] *= (tone.mean() / tone) ** 0.7
            light = a[:, :, :3].mean(2, keepdims=True)
            a[:, :, :3] *= np.clip(light / float((light * weight).sum() / (weight.sum() * w)), 0.02, 6) ** 0.8
        # sun on the slab: seen in the doors it would look like a sticker
        under = a[: h // 2, :, :3]
        mean_ = under.mean()
        under *= np.minimum(1, 2.2 * mean_ / np.maximum(under.max(2, keepdims=True), 1e-6)) ** 0.75
        now = float((a[:, :, :3] * weight).sum() / (weight.sum() * w * 3))
        a[:, :, :3] *= mean / now
        print("RADIANCE", name, now, "->", mean, "peak", a[:, :, :3].max())
        if mode == "night":  # half the size: read during the fade, it must open at once
            a = a.reshape(h // 2, 2, w // 2, 2, 4).mean(axis=(1, 3))
            h, w = h // 2, w // 2
        out = bpy.data.images.new(name, w, h, float_buffer=True, is_data=True)
        out.pixels.foreach_set(a.astype(np.float32).ravel())
        out.file_format = "HDR"
        out.filepath_raw = os.path.abspath(OUT + name + ".hdr")
        out.save()
