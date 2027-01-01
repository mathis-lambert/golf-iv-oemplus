"""Restored factory bay. Scanned brick and concrete with working high windows."""

from math import pi
import bpy
from mathutils import Vector


def build(material, box, load, model, place):
    brick = material("Masonry", (0.26, 0.12, 0.08))
    tree = brick.node_tree
    p = next(x for x in tree.nodes if x.type == "BSDF_PRINCIPLED")
    uv = tree.nodes.new("ShaderNodeTexCoord")
    mapping = tree.nodes.new("ShaderNodeMapping")
    mapping.inputs["Scale"].default_value = (13.333, 13.333, 13.333)
    tree.links.new(uv.outputs["UV"], mapping.inputs[0])
    for name, socket in [("diff", "Base Color"), ("nor_gl", "Normal"), ("rough", "Roughness")]:
        tex = tree.nodes.new("ShaderNodeTexImage")
        tex.image = load("brick_" + name + ".jpg", name != "diff")
        tree.links.new(mapping.outputs[0], tex.inputs[0])
        source = tex.outputs["Color"]
        if name == "nor_gl":
            normal = tree.nodes.new("ShaderNodeNormalMap")
            normal.inputs["Strength"].default_value = 0.85
            tree.links.new(source, normal.inputs["Color"])
            source = normal.outputs[0]
        tree.links.new(source, p.inputs[socket])
    steel = material("Graphite", (0.016, 0.022, 0.025), 0.57, 0.35)
    aluminium = material("Brushed", (0.22, 0.25, 0.27), 0.77, 0.27)
    stone = material("Skirting", (0.13, 0.129, 0.117), 0.06, 0.76)
    enamel = material("Enamel", (0.035, 0.058, 0.068), 0.46, 0.29)
    amber = material("Varnish", (0.58, 0.218, 0.019), 0.24, 0.35)
    for xyz, rotation in [((-6.15, 0, 3.8), (pi / 2, 0, pi / 2)), ((0, 5.75, 3.8), (pi / 2, 0, 0))]:
        bpy.ops.mesh.primitive_plane_add(size=24, location=xyz, rotation=rotation)
        wall = bpy.context.object
        wall.name = "Set_Brick"
        wall.data.materials.append(brick)

    def bar(x, y, z, w, l, h, mat=steel, b=0.004):
        return box("Set_Beam", (x, y, z), (w, l, h), mat, b)

    for i in range(-2, 3):
        y = i * 2.9
        for dz in [0, 0.16]:
            bar(-6.07 + dz, y, 2.45, 0.025, 0.195, 4.9)
            bar(y, 5.67 - dz, 2.45, 0.195, 0.025, 4.9)
        bar(-5.987, y, 2.45, 0.17, 0.025, 4.9)
        bar(y, 5.59, 2.45, 0.025, 0.17, 4.9)
    for z in [0.07, 0.71, 2.9, 3.06]:
        bar(-6.02, 0, z, 0.11, 15, 0.07, steel)
        bar(0, 5.60, z, 16, 0.14, 0.08, steel)
    bar(0, 5.7, 0.37, 16, 0.092, 0.7, stone)
    bar(-6.1, 0, 0.37, 0.09, 15, 0.7, stone)
    # Workshop windows: independent exterior transoms and frosted daylight glazing.
    glass = material("Translucent daylight", (0.36, 0.43, 0.48), 0.25, 0.25)
    shader = next(x for x in glass.node_tree.nodes if x.type == "BSDF_PRINCIPLED")
    shader.inputs["Emission Color"].default_value = (0.82, 0.91, 1, 1)
    shader.inputs["Emission Strength"].default_value = 2.85
    for y in [-4.35, -1.45, 1.45, 4.35]:
        bar(-6.02, y, 2.33, 0.115, 2.49, 2.66, steel)
        bar(-5.956, y, 2.33, 0.028, 2.36, 2.5, glass)
        bar(-5.945, y, 1.008, 0.278, 2.635, 0.085, stone)
        for i in range(-2, 3):
            bar(-5.897, y + i * 0.398, 2.33, 0.071, 0.036, 2.56)
        for i in range(-2, 3):
            bar(-5.901, y, 2.33 + i * 0.422, 0.077, 2.4, 0.031)
        bpy.ops.object.light_add(type="AREA", location=(-5.775, y, 2.56))
        light = bpy.context.object
        light.data.energy = 125
        light.data.shape = "RECTANGLE"
        light.data.size = 2.3
        light.data.size_y = 2.4
        light.data.color = (0.75, 0.87, 1)
        light.rotation_euler = Vector((1, 0, -0.52)).to_track_quat("-Z", "Y").to_euler()
    # Service cabinets, suspended outlet rails and worktops.
    for i in range(5):
        y = 1 + i * 1.03
        bar(-5.354, y, 0.529, 0.711, 1.02, 0.919, enamel, 0.014)
        bar(-5.354, y, 0.984, 0.77, 1.029, 0.056, stone)
        for j in range(5):
            z = 0.183 + j * 0.164
            bar(-4.986, y, z, 0.035, 0.965, 0.151, enamel)
            bar(-4.962, y, z + 0.046, 0.04, 0.913, 0.018, aluminium)
    bar(-2.885, 5.54, 1.087, 5.2, 0.03, 0.046, steel)
    for x in [-4.88, -4.23, -3.96, -1.23]:
        bar(x, 5.514, 1.09, 0.075, 0.05, 0.083, aluminium)
    for i in [-2, -1, 0]:
        x = i * 2.85 + 1.4
        bar(x, 5.39, 2.798, 1.94, 0.19, 0.085, aluminium)
        bar(x, 5.29, 2.781, 1.9, 0.065, 0.044, glass)
    bpy.ops.object.text_add(location=(-1.512, 5.705, 2.094), rotation=(pi / 2, 0, 0))
    sign = bpy.context.object
    sign.data.align_x = "CENTER"
    sign.data.align_y = "CENTER"
    sign.data.body = "04"
    sign.data.size = 1.11
    sign.data.extrude = 0.016
    sign.data.materials.append(amber)
    chest = model("7bd")
    place(chest, 1.24, pi / 2, (1.468, 4.78, 0))
    # Sun through a high gridded opening right of frame.
    for i in range(-14, 15):
        beam = bar(4.29, i * 0.567, 3.7, 0.11, 0.056, 7.4)
        beam.visible_camera = False
    for i in range(11):
        beam = bar(4.29, 0, 0.74 * i, 0.11, 16, 0.065)
        beam.visible_camera = False
    bpy.ops.object.light_add(type="SUN")
    sun = bpy.context.object
    sun.data.energy = 7
    sun.data.angle = 0.009
    sun.data.color = (1, 0.72, 0.44)
    sun.rotation_euler = Vector((-1, 0.32, -0.64)).to_track_quat("-Z", "Y").to_euler()
