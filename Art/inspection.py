"""Neutral material study. The topology pass uses the actual quad edges."""

import bpy
from mathutils import Vector
import variants


def studio(scene, parts, shot):
    variants.console(parts, True)
    cam = scene.camera
    cam.data.lens = 53
    cam.data.dof.use_dof = False
    cam.data.clip_start = 0.01
    scene.view_settings.exposure = -0.85
    keep = (
        "Cabin_Dash",
        "Cabin_Air",
        "Cabin_Hazard",
        "Cabin_SeatRoller",
        "Cabin_SeatGrip",
        "Cabin_SeatHeat",
        "Cabin_Switch",
        "Cabin_Gamma",
        "Cabin_Inlay",
        "Cabin_Climatronic",
        "Cabin_Fascia",
        "Cabin_Cluster",
        "Cabin_Cup",
        "Cabin_Traction",
        "Cabin_Demist",
        "Cabin_ClimatePrintSwitches",
    )
    for o in scene.objects:
        o.hide_render = (
            not o.name.startswith(keep)
            or o.name == "Cabin_Cluster_Lens"
            or o.name.startswith("Cabin_SwitchBlank")
        )
    bg = next(n for n in scene.world.node_tree.nodes if n.type == "BACKGROUND")
    bg.inputs[1].default_value = 0.18
    tree = scene.world.node_tree
    tree.links.remove(bg.inputs[0].links[0])
    bg.inputs[0].default_value = (0.092, 0.109, 0.135, 1)
    for pos, power, w, h in [
        ((1.5, 0.1, 1.56), 90, 1.4, 0.15),
        ((-0.4, -1.7, 1.7), 150, 1.9, 0.45),
        ((-1.25, 0.25, 1.1), 32, 0.95, 0.5),
        ((0.01, 0.88, 1.44), 17, 1.2, 0.7),
    ]:
        bpy.ops.object.light_add(type="AREA", location=pos)
        lamp = bpy.context.object
        lamp.data.shape = "RECTANGLE"
        lamp.data.energy = power
        lamp.data.size = w
        lamp.data.size_y = h
        lamp.rotation_euler = (Vector((0, -0.52, 0.8)) - lamp.location).to_track_quat("-Z", "Y").to_euler()
    clay = bpy.data.materials.new("Contrôle · argile")
    clay.use_nodes = True
    p = next(x for x in clay.node_tree.nodes if x.type == "BSDF_PRINCIPLED")
    p.inputs["Base Color"].default_value = (0.29, 0.31, 0.33, 1)
    p.inputs["Roughness"].default_value = 0.38
    for o in parts:
        if not o.hide_render:
            o.data.materials.clear()
            o.data.materials.append(clay)
    shot("Volume", (-1.14, 1.53, 1.39), (-0.045, -0.51, 0.746))
    cam.data.lens = 34
    shot("Insert", (0.51, 0.045, 1.04), (0.32, -0.375, 0.876))
    wire = bpy.data.materials.new("Contrôle · arêtes")
    wire.use_nodes = True
    p = next(x for x in wire.node_tree.nodes if x.type == "BSDF_PRINCIPLED")
    p.inputs["Base Color"].default_value = (0.003, 0.009, 0.014, 1)
    p.inputs["Specular IOR Level"].default_value = 0
    for o in parts:
        if o.name.startswith(
            (
                "Cabin_DashUpperSkin",
                "Cabin_DashBagCover",
                "Cabin_DashGloveDoor",
                "Cabin_DashVisor",
                "Cabin_DashStackCove",
                "Cabin_FasciaCheek",
            )
        ):
            o.data.materials.append(wire)
            mod = o.modifiers.new("Arêtes des quadrilatères", "WIREFRAME")
            mod.thickness = 0.00096
            mod.use_replace = False
            mod.use_even_offset = False
            mod.material_offset = 1
    cam.data.lens = 48
    shot("Topologie", (0.74, 0.67, 1.26), (0.106, -0.46, 0.79))
