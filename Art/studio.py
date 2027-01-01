"""HDR radiance environment with scanned rough concrete, real-world camera units."""

import os
import bpy
from math import radians
import variants
import articulation
from mathutils import Vector, Matrix


def load(name, data=False):
    image = bpy.data.images.load(os.path.abspath("Art/" + name), check_existing=True)
    if data:
        image.colorspace_settings.name = "Non-Color"
    return image


def use_gpu(scene):
    prefs = bpy.context.preferences.addons["cycles"].preferences
    if "METAL" in {x[0] for x in prefs.get_device_types(bpy.context)}:
        prefs.compute_device_type = "METAL"
        prefs.get_devices()
        for d in prefs.devices:
            d.use = d.type == "METAL"
        scene.cycles.device = "GPU"


def stage(scene, material, args):
    scene.render.engine = "CYCLES"
    use_gpu(scene)
    scene.cycles.max_bounces = 10
    scene.cycles.transmission_bounces = 8
    scene.cycles.glossy_bounces = 4
    scene.cycles.use_denoising = "raw" not in args
    scene.cycles.sample_clamp_indirect = 7
    scene.render.film_transparent = False
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "JPEG"
    scene.render.image_settings.quality = 98
    scene.view_settings.look = "AgX - Medium High Contrast"
    scene.world = bpy.data.worlds.new("Workshop")
    scene.world.use_nodes = True
    tree = scene.world.node_tree
    env = tree.nodes.new("ShaderNodeTexEnvironment")
    tex = tree.nodes.new("ShaderNodeTexCoord")
    mapping = tree.nodes.new("ShaderNodeMapping")
    mapping.inputs["Rotation"].default_value[2] = radians(44 if "hangar" in args else 240)
    tree.links.new(tex.outputs["Generated"], mapping.inputs["Vector"])
    tree.links.new(mapping.outputs[0], env.inputs[0])
    env.image = load(("autoshop_01" if "hangar" in args else "aerodynamics_workshop") + ".hdr")
    bg = next(n for n in tree.nodes if n.type == "BACKGROUND")
    tree.links.new(env.outputs[0], bg.inputs[0])
    bg.inputs[1].default_value = 1.0
    scene.view_settings.exposure = -0.34
    for pos, power, col, w, h in [
        ((4.65, -2.4, 3.78), 540, (0.80, 0.9, 1), 5.2, 0.72),
        ((-2, -3.6, 3.1), 310, (1, 0.97, 0.89), 3, 0.46),
        ((1.1, 4, 3.8), 550, (1, 0.86, 0.66), 4, 0.57),
        ((-2.8, 1.68, 3.4), 390, (0.8, 0.89, 1), 4.7, 0.31),
    ]:
        bpy.ops.object.light_add(type="AREA", location=pos)
        light = bpy.context.object
        light.data.energy = power
        light.data.shape = "RECTANGLE"
        light.data.size = w
        light.data.size_y = h
        light.data.color = col
        light.rotation_euler = (Vector((0, 0, 0.65)) - light.location).to_track_quat("-Z", "Y").to_euler()

    # Studio floor at the loaded contact patch. The far edge blends into the HDR panorama.
    bpy.ops.mesh.primitive_plane_add(size=70)
    floor = bpy.context.object
    floor.name = "Set_Concrete"
    mat = material("Garage floor", (0.21, 0.21, 0.21), 0.06, 0.43)
    floor.data.materials.append(mat)
    tree = mat.node_tree
    p = next(x for x in tree.nodes if x.type == "BSDF_PRINCIPLED")
    uv = tree.nodes.new("ShaderNodeTexCoord")
    mapping = tree.nodes.new("ShaderNodeMapping")
    mapping.inputs["Scale"].default_value = (12, 12, 12)
    tree.links.new(uv.outputs["UV"], mapping.inputs[0])
    for name, socket in [("diff", "Base Color"), ("nor_gl", "Normal"), ("rough", "Roughness")]:
        tex = tree.nodes.new("ShaderNodeTexImage")
        tex.image = load("garage_" + name + ".jpg", name != "diff")
        tree.links.new(mapping.outputs[0], tex.inputs[0])
        source = tex.outputs["Color"]
        if name == "nor_gl":
            normal = tree.nodes.new("ShaderNodeNormalMap")
            normal.inputs["Strength"].default_value = 0.21
            tree.links.new(source, normal.inputs["Color"])
            source = normal.outputs[0]
        if name == "rough":
            node = tree.nodes.new("ShaderNodeMath")
            node.operation = "MULTIPLY"
            node.inputs[1].default_value = 0.71
            tree.links.new(source, node.inputs[0])
            source = node.outputs[0]
        tree.links.new(source, p.inputs[socket])
    bpy.ops.object.camera_add()
    cam = bpy.context.object
    scene.camera = cam
    cam.data.lens = 55
    cam.data.dof.use_dof = True
    cam.data.dof.aperture_fstop = 4.5


def save_cockpit(scene, parts, cameras):
    """Keep the original editable parts and all distinct cabin viewpoints."""
    bpy.data.objects.remove(scene.camera, do_unlink=True)
    scene.camera = cameras["Conduite"]
    scene.render.resolution_x = 2560
    scene.render.resolution_y = 1440
    scene.cycles.samples = 48
    scene.render.filepath = "//Habitacle.jpg"
    articulation.organize(parts)
    bpy.ops.object.select_all(action="DESELECT")
    for obj in parts:
        if not obj.visible_camera:
            obj.hide_set(True)
    for area in bpy.context.screen.areas:
        if area.type == "VIEW_3D":
            space = area.spaces.active
            space.clip_start = 0.005
            space.overlay.show_overlays = False
            space.shading.color_type = "MATERIAL"
            space.shading.show_cavity = True
            space.region_3d.view_perspective = "CAMERA"
    bpy.ops.file.pack_all()
    bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath("Art/Habitacle.blend"))


def render(scene, parts, out, args):
    cam = scene.camera
    cameras = {}
    originals = [(o, o.matrix_world.copy()) for o in parts]

    def shot(name, position, target, turn=0, shift=0, focus=None):
        for o, mat in originals:
            if o.parent is None or o.parent.type == "EMPTY":
                o.matrix_world = Matrix.Rotation(radians(turn), 4, "Z") @ mat
        cam.location = position
        cam.rotation_euler = (Vector(target) - cam.location).to_track_quat("-Z", "Y").to_euler()
        cam.data.dof.focus_distance = focus or (Vector(target) - cam.location).length - 0.7
        cam.data.shift_x = shift
        if "cameras" in args:
            # The two radio variants share a viewpoint.
            if name != "Origine":
                view = bpy.data.objects.new("Vue · " + name, cam.data.copy())
                view.location = cam.location
                view.rotation_euler = cam.rotation_euler
                view.data.display_size = 0.04
                scene.collection.objects.link(view)
                cameras[name] = view
            return
        only = [a[5:] for a in args if a.startswith("only=")]
        if only and name not in only:
            return
        high = "final" in args
        scene.cycles.samples = (80 if high else 20) if "raw" in args else (48 if high else 10)
        scene.cycles.adaptive_threshold = 0.031
        if name in ("Side", "Rear", "Bouclier", "Jante"):
            scene.cycles.samples = min(scene.cycles.samples, 32)
        if name in (
            "Cadrans",
            "Passager",
            "Aerateurs",
            "Commandes",
            "Selecteur",
            "Gamma",
            "Radio",
            "Pommeau",
        ):
            scene.cycles.samples = min(scene.cycles.samples, 36)
        scene.render.resolution_x = 2560 if high else 1080
        scene.render.resolution_y = 1324 if high else 558
        if high and name in (
            "Selecteur",
            "Gamma",
            "Radio",
            "Pommeau",
            "Aerateurs",
            "OptiqueAvant",
            "Repetiteur",
            "HautHayon",
            "OptiqueArriere",
            "Freinage",
            "Hayon",
            "HayonDetail",
            "PareBrise",
            "Vitres",
            "Montant",
            "RetroDroit",
            "Sigle",
            "Poignee",
            "Direction",
            "Commodo",
            "Pedales",
            "Porte",
            "PorteBois",
            "Insert",
            "Topologie",
            "Passager",
        ):
            scene.render.resolution_x = 1920
            scene.render.resolution_y = 992
            scene.cycles.samples = min(scene.cycles.samples, 30)
        if name == "Commandes":
            scene.render.resolution_y = 840 if high else 360
        if name in ("Origine", "Conduite"):
            scene.render.resolution_y = 1440 if high else 608
        if "wire" in args:
            scene.render.resolution_y = 1730 if high else 730
            scene.cycles.samples = 30 if high else 10
        if high:
            scene.render.filepath = os.path.join(out, name + ".jpg")
        else:
            scene.render.filepath = "/tmp/" + name + ("-h" if "hangar" in args else "-p") + ".jpg"
        if name == "Garage" and "save" in args:
            articulation.organize(parts)
            for view in bpy.context.screen.areas:
                if view.type == "VIEW_3D":
                    view.spaces.active.region_3d.view_perspective = "CAMERA"
                    view.spaces.active.overlay.show_overlays = False
            scene.render.filepath = "//../.build/Atelier.jpg"
            bpy.ops.file.pack_all()
            bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath("Art/Atelier.blend"))
            scene.render.filepath = os.path.join(out, name + ".jpg") if high else "/tmp/" + name + "-p.jpg"
            if "hero" not in args:
                return
        bpy.ops.render.render(write_still=True)

    if "wire" in args:
        import filament

        filament.render(scene, parts, shot, "save" in args)
        return
    if "sheet" in args:
        scene.render.resolution_percentage = 60
        for i in [0, 60, 120, 180, 240, 300]:
            next(n for n in scene.world.node_tree.nodes if n.type == "MAPPING").inputs[
                "Rotation"
            ].default_value[2] = radians(i)
            shot("env" + str(i), (5.59, -7.28, 1.03), (0, 0, 0.775), 0, -0.116, 8.17)
    if "hero" in args or "save" in args:
        shot("Garage", (5.59, -7.28, 1.03), (0, 0, 0.775), 0, -0.116, 8.17)
    if "side" in args:
        shot("Side", (6.33, -8.51, 1.07), (0, 0, 0.765), -53, -0.115, 9.78)
    if "rear" in args:
        shot("Rear", (5.88, -7.89, 1.19), (0, 0, 0.78), -104, -0.12, 8.66)
    if "bumper" in args:
        cam.data.lens = 56
        cam.data.dof.aperture_fstop = 11
        shot("Bouclier", (2.23, -4.55, 0.976), (0, -1.89, 0.614), 180, 0, 3.38)
    if "wheel" in args:
        cam.data.lens = 52
        cam.data.dof.aperture_fstop = 8
        shot("Jante", (2.55, -2.21, 0.57), (0.78, -1.176, 0.399), 0, 0, 1.97)

    if "exterior" in args:
        cam.data.clip_start = 0.008
        cam.data.dof.aperture_fstop = 14
        cam.data.lens = 60
        shot("Hayon", (1.36, 5.61, 1.376), (0, 1.81, 0.853), 0, 0, 3.89)
        shot("HayonDetail", (1.264, 2.98, 1.349), (0.544, 1.843, 0.966), 0, 0, 1.388)
        shot("PareBrise", (-0.84, -3.60, 1.615), (0, -0.61, 1.17), 0, 0, 2.98)
        cam.data.type = "ORTHO"
        cam.data.ortho_scale = 2.52
        cam.data.dof.use_dof = False
        shot("Profil", (3.4, 0.26, 0.868), (0.72, 0.26, 0.868))
        shot("ProfilDroit", (-3.4, 0.26, 0.868), (-0.72, 0.26, 0.868))
        cam.data.type = "PERSP"
        cam.data.dof.use_dof = True
        shot("Vitres", (4.39, 1.83, 1.35), (0.72, 0.33, 1.003), 0, 0, 4.02)
        cam.data.dof.use_dof = False
        shot("Montant", (1.59, 0.66, 1.007), (0.78, 0.367, 0.966))
        cam.data.dof.use_dof = True
        shot("RetroDroit", (-1.226, 0.113, 1.104), (-0.827, -0.514, 0.97), 0, 0, 0.74)
        shot("Sigle", (0.185, -2.556, 0.746), (0, -2.02, 0.663), 0, 0, 0.565)
        shot("Poignee", (1.51, 0.42, 0.94), (0.828, 0.211, 0.795), 0, 0, 0.754)
    if "lamps" in args:
        from lighting_parts import set_lights

        cam.data.clip_start = 0.008
        cam.data.dof.aperture_fstop = 16
        cam.data.lens = 60
        stops = {"OpticBackL_Brake", "OpticBackR_Brake", "OpticCentre_Brake"}
        set_lights(parts, stops)
        shot("Freinage", (1.36, 5.61, 1.376), (0, 1.81, 0.853), 0, 0, 3.89)
        cam.data.lens = 71
        set_lights(parts, stops | {"OpticBackL_RearIndicator"})
        shot("OptiqueArriere", (1.18, 2.875, 0.953), (0.655, 1.874, 0.833), 0, 0, 1.132)
        set_lights(parts, {"OpticFrontL_Dipped", "OpticFrontL_FrontIndicator"})
        shot("OptiqueAvant", (1.22, -2.59, 0.809), (0.555, -1.94, 0.67), 0, 0, 0.933)
        cam.data.dof.use_dof = False
        set_lights(parts, {"OpticFrontL_Repeater"})
        shot("Repetiteur", (1.146, -1.022, 0.855), (0.815, -0.884, 0.804))
        set_lights(parts, set())
        cam.data.lens = 64
        shot("HautHayon", (0.89, 2.52, 1.56), (0.48, 1.53, 1.286))
        cam.data.dof.use_dof = True
    if "mechanics" in args:
        import studies
        cam.data.clip_start = 0.008
        cam.data.type = "PERSP"
        cam.data.dof.use_dof = False
        cam.data.lens = 61
        with studies.study(parts, originals, studies.doors):
            shot("Ouvrants", (7.84, 3.40, 2.16), (0.39, 0.17, 0.745))
        with studies.study(parts, originals, studies.front):
            shot("BlocOptique", (1.84, -0.96, 0.725), (0, -0.05, 0.248))
        with studies.study(parts, originals, studies.wheel):
            shot("EclateRoue", (1.69, -3.86, 1.13), (0.07, 0, 0.446))
    if "driver" in args:
        args.append("fit")
    if "switch" in args or "cabin" in args or "detail" in args or "fit" in args or "cluster" in args:
        scene.view_settings.exposure = 0.37
        nodes = scene.world.node_tree.nodes
        next(n for n in nodes if n.type == "MAPPING").inputs["Rotation"].default_value[2] = radians(22)
        next(n for n in nodes if n.type == "BACKGROUND").inputs[1].default_value = 1.5
        for pos, target, w, h, power in [
            ((0.395, -0.136, 0.53), (0.37, -0.47, 0.365), 0.19, 0.062, 1.3),
            ((0.32, -0.205, 0.975), (0.32, -0.39, 0.853), 0.31, 0.076, 0.57),
            ((0.03, 0.39, 1.18), (0, -0.49, 0.74), 1, 0.25, 7.5),
            ((0.56, 0.04, 1.106), (0.048, -0.51, 0.66), 0.48, 0.37, 4.1),
            ((-0.42, 0.15, 0.822), (0.12, -0.45, 0.64), 0.33, 0.25, 4.2),
        ]:
            bpy.ops.object.light_add(type="AREA", location=pos)
            lum = bpy.context.object
            lum.data.shape = "RECTANGLE"
            lum.data.size = w
            lum.data.size_y = h
            lum.data.energy = power
            lum.data.specular_factor = 0.18
            lum.visible_glossy = False
            lum.rotation_euler = (Vector(target) - lum.location).to_track_quat("-Z", "Y").to_euler()
        for o in parts:
            if o.name.startswith(("Cabin_SeatLeft", "Cabin_SeatRight")) and not any(
                k in o.name for k in ("Cushion", "Thigh", "Frame", "Rail", "Buckle", "Release")
            ):
                o.visible_camera = False
    if "driver" in args:
        cam.data.clip_start = 0.005
        cam.data.lens = 40
        cam.data.dof.aperture_fstop = 13
        shot("Direction", (0.36, 0.733, 1.076), (0.32, -0.23, 0.821), 0, 0, 0.866)
        wheel = [o for o in parts if o.name.startswith("Cabin_Wheel") and o.visible_camera]
        for o in wheel:
            o.visible_camera = False
        shot("Commodo", (0.565, -0.109, 0.926), (0.470, -0.29, 0.814), 0, 0, 0.224)
        for o in wheel:
            o.visible_camera = True
        cam.data.lens = 44
        shot("Porte", (0.393, 0.031, 0.907), (0.663, -0.151, 0.808), 0, 0, 0.345)
        cam.data.lens = 39
        shot("PorteBois", (0.313, 0.10, 0.887), (0.636, -0.123, 0.660), 0, 0, 0.448)
        cam.data.lens = 26
        for o in parts:
            if o.name.startswith("Cabin_SeatLeft"):
                o.visible_camera = False
        shot("Pedales", (0.319, -0.047, 0.481), (0.374, -0.449, 0.372), 0, 0, 0.418)
        for o in parts:
            if o.name.startswith("Cabin_SeatLeft") and any(
                k in o.name for k in ("Cushion", "Thigh", "Frame", "Rail", "Buckle", "Release")
            ):
                o.visible_camera = True
    if "switch" in args or "detail" in args:
        cam.data.clip_start = 0.005
        cam.data.dof.aperture_fstop = 22
        cam.data.lens = 58
        variants.console(parts, True)
        shot("Commandes", (0.092, 0.023, 0.872), (0, -0.385, 0.784), 0, 0, 0.426)
        variants.console(parts, False)
    if "fit" in args or "detail" in args:
        cam.data.clip_start = 0.01
        cam.data.dof.aperture_fstop = 13
        cam.data.lens = 64
        shot("Aerateurs", (0, 0.09, 0.925), (0, -0.39, 0.819), 0, 0, 0.49)
        cam.data.lens = 34
        shot("Selecteur", (0.559, 0.099, 0.882), (0.596, -0.38, 0.774), 0, 0, 0.47)
    if "fit" in args or "detail" in args or "cluster" in args:
        cam.data.clip_start = 0.01
        cam.data.lens = 20
        cam.data.dof.aperture_fstop = 13
        shot("Cadrans", (0.32, -0.162, 0.913), (0.32, -0.38, 0.875), 0, 0, 0.223)
    if "fit" in args or "detail" in args:
        cam.data.lens = 37
        shot("Passager", (0.18, 0.27, 0.937), (-0.324, -0.392, 0.722), 0, 0, 0.817)
    if "cabin" in args:
        cam.data.lens = 22.94
        cam.data.dof.aperture_fstop = 8
        cam.data.clip_start = 0.01
        variants.console(parts, True)
        shot("Origine", (0.289, 0.79, 1.027), (0.023, -0.46, 0.79), 0, 0, 1.11)
        variants.console(parts, False)
        shot("Conduite", (0.289, 0.79, 1.027), (0.023, -0.46, 0.79), 0, 0, 1.01)
    if "detail" in args:
        cam.data.clip_start = 0.01
        cam.data.lens = 45
        cam.data.dof.aperture_fstop = 10
        variants.console(parts, True)
        shot("Gamma", (0.053, 0.21, 0.797), (0, -0.389, 0.642), 0, 0, 0.62)
        variants.console(parts, False)
        shot("Radio", (0.094, 0.268, 0.808), (0, -0.389, 0.666), 0, 0, 0.689)
        shot("Pommeau", (0.186, 0.093, 0.866), (0, -0.15, 0.571), 0, 0, 0.36)
    if "cameras" in args:
        save_cockpit(scene, parts, cameras)
        return
    if "inspect" in args:
        import inspection

        inspection.studio(scene, parts, shot)
