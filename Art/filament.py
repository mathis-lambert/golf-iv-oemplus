"""Cycles proof from evaluated edge geometry. No screen-space grid or image overlay."""

import bpy
from mathutils import Vector
from shell_mesh import is_panel


def render(scene, parts, shot, save):
    # Three-door configuration of the submitted views. The shutter is opaque in this study.
    for obj in scene.objects:
        obj.hide_render = True
        if obj.type == "MESH":
            obj.hide_set(True)
    for o in parts:
        if "_TyreAlt" in o.name or o.name.startswith(("Aristo_", "Spacer_")):
            continue
        if o.name.startswith(("Five", "Cabin_", "Rack_", "Wing_", "Sport_", "AerialShort_", "Six_", "Mesh_")):
            continue
        o.hide_render = False
        o.hide_set(False)
        name = o.name
        dark = any(
            k in name
            for k in (
                "Tyre",
                "Bead",
                "Valve",
                "Grille",
                "Shoulder",
                "Sidewall",
                "Housing",
                "Inlet",
                "Slat",
                "Rubber",
                "Recess",
                "Grip",
            )
        )
        o.data.materials.clear()
        o.data.materials.append(
            tire if dark else (window if "Windows" in name or "Windscreen" in name else silver)
        )
        # For complex machined internals show the solid, instead of exposing hidden rotor layers.
        if "Cover" in name and name.startswith("Optic"):
            o.data.materials[0] = lens
        # A wire cage over the glass is enough to read each optical insert.
        # Avoid stacking wire modifiers on thousands of prisms and filaments.
        if name.startswith("Optic") and (
            not name.endswith("Cover")
            or name.endswith(("PrismCover", "CapsulesCover", "AmberCover", "CondenserCover"))
        ):
            continue
        if name.startswith(("Brake_", "Suspension_", "Aerial")) or name.endswith("TyreLabel"):
            continue
        if len(o.data.polygons) > 12000 or name.startswith("Plate_Type"):
            continue
        o.data.materials.append(line)
        wire = o.modifiers.new("Arêtes réelles", "WIREFRAME")
        wire.use_replace = False
        wire.use_even_offset = False
        wire.thickness = 0.0021 if is_panel(name) else 0.0012
        wire.material_offset = 1
        wire.offset = 1
        wire.use_boundary = True
    bg = next(n for n in scene.world.node_tree.nodes if n.type == "BACKGROUND")
    bg.inputs[1].default_value = 0.73
    nt = scene.world.node_tree
    nt.links.remove(bg.inputs[0].links[0])
    bg.inputs[0].default_value = (0.94, 0.94, 0.94, 1)
    bpy.ops.mesh.primitive_plane_add(size=1000, location=(0, 0, -0.006))
    bpy.context.object.data.materials.append(floor)
    for pos, power, w in [((2, -4, 5), 550, 4), ((-4, 1, 3), 280, 3), ((2, 4, 4), 360, 3)]:
        bpy.ops.object.light_add(type="AREA", location=pos)
        lamp = bpy.context.object
        lamp.data.size = w
        lamp.data.energy = power
        lamp.rotation_euler = (Vector((0, 0, 0.7)) - lamp.location).to_track_quat("-Z", "Y").to_euler()
    scene.camera.data.lens = 66
    scene.camera.data.dof.use_dof = False
    scene.view_settings.exposure = 0.44
    scene.cycles.use_denoising = False
    scene.cycles.max_bounces = 4
    if save:
        import os

        scene.render.resolution_x = 2560
        scene.render.resolution_y = 1730
        scene.cycles.samples = 30
        bpy.ops.file.pack_all()
        scene.camera.location = (5.44, -6.32, 1.94)
        scene.camera.rotation_euler = (
            (Vector((0, -0.075, 0.716)) - scene.camera.location).to_track_quat("-Z", "Y").to_euler()
        )
        bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath("Art/Controle-3p.blend"))
    shot("Avant-3p", (5.44, -6.32, 1.94), (0, -0.075, 0.716))
    shot("Arriere-3p", (-5.67, 6.17, 1.74), (0, 0.073, 0.716))


def materials(material):
    global silver, window, line, tire, floor, lens
    silver = material("Porcelaine", (0.23, 0.24, 0.25), 0.28, 0.39)
    tire = material("Patin", (0.064, 0.066, 0.071), 0.14, 0.5)
    window = material("Verre mat", (0.255, 0.27, 0.29), 0.09, 0.32)
    line = material("Arêtes", (0.001, 0.001, 0.001), 0, 1)
    p = next(x for x in line.node_tree.nodes if x.type == "BSDF_PRINCIPLED")
    p.inputs["Specular IOR Level"].default_value = 0
    lens = material("Polycarbonate mat", (0.11, 0.126, 0.132), 0.14, 0.42)
    p = next(x for x in lens.node_tree.nodes if x.type == "BSDF_PRINCIPLED")
    p.inputs["Alpha"].default_value = 0.48
    floor = material("Cyclorama", (0.808, 0.81, 0.82), 0, 0.75)
