"""Golf 1J hatchback assembly. Dimensions in metres, road at Z=0."""

from math import pi
import bpy
from mathutils import Matrix
import bodywork
import wheels
import roundels
import wing_mirrors
import side_glass
import glazing
import aerial
import wipers
import tailgate


def build(base, material, box):
    rubber = material("Trim", (0.008, 0.009, 0.011), 0.01, 0.44)
    alu = material("RackAluminium", (0.26, 0.28, 0.29), 0.72, 0.23)
    louvre = material("Louvre", (0.016, 0.017, 0.018), 0.02, 0.37)
    paint = bpy.data.materials["Paint2"]
    parts = []

    def bar(name, loc, size, mat=rubber, bev=0.01):
        obj = box(name, loc, size, mat, bev)
        parts.append(obj)
        return obj

    for o in base:
        name = o.name
        if name.startswith(
            (
                "Tyre_low",
                "WheelRimBack",
                "Badge2_front.078",
                "LicenseFront",
                "Badge2_front.077_Black",
                "Badge2_front.077_Chrome",
                "Badge_back",
                "WingMirror",
                "Windscreen",
                "Window",
                "Tailgate.",
            )
        ):
            bpy.data.objects.remove(o, do_unlink=True)
            continue
        parts.append(o)
        if name.startswith(("Doors", "QuarterAndRoof")):
            bodywork.remove_original_strips(o)
            dup = o.copy()
            dup.data = o.data.copy()
            bpy.context.collection.objects.link(dup)
            dup.name = "Five_" + name
            o.name = "Three_" + name
            parts.append(dup)
            for panel, five in ((o, False), (dup, True)):
                for v in panel.data.vertices:
                    _, y, z = v.co
                    y, z = side_glass.aperture(y * 1000, z * 1000, five, name.startswith("Doors"))
                    v.co.y, v.co.z = y / 1000, z / 1000
                panel.data.update()
        elif name.startswith("Spoiler"):
            o.name = "Wing_" + name
        elif name.startswith(("BadgeR32", "Exhaust", "BumperFront_Cut.032")):
            o.name = "Sport_" + name
    cap = paint.copy()
    cap.name = "MirrorCap"
    parts.extend(wing_mirrors.build(material, cap, rubber))
    roundels.exterior(parts, rubber, bpy.data.materials["Chrome"])
    bpy.context.view_layer.update()
    glazing.build(parts, material, rubber)
    side_glass.build(parts, material, rubber)
    tailgate.lower(parts, paint, rubber)
    tailgate.release(parts, material, rubber, bpy.data.materials["Chrome"])
    bodywork.door_trim(parts, rubber, paint)
    bodywork.fascia(parts, rubber, paint, louvre)
    for y in (-0.18, 0.82):
        for s in (-1, 1):
            bar("Rack_Foot", (s * 0.504, y, 1.357), (0.088, 0.13, 0.119), rubber, 0.025)
        bar("Rack_Bar", (0, y, 1.424), (1.19, 0.067, 0.033), alu, 0.014)
    aerial.build(parts, rubber, louvre)
    for front in (True, False):
        side = -1 if front else 1
        z = 0.431 if front else 0.457
        y = -2.076 if front else 2.051
        bar("Plate_Frame", (0, y, z), (0.515, 0.015, 0.115), rubber, 0.006)
        bar(
            "Plate_Inlay",
            (0, y + side * 0.009, z),
            (0.499, 0.004, 0.099),
            material("Plate" + str(side), (0.61, 0.63, 0.61), 0.08, 0.32),
            0.002,
        )
        bar(
            "Plate_EU",
            (side * 0.234, y + side * 0.012, z),
            (0.029, 0.002, 0.098),
            material("EUBlue" + str(side), (0.005, 0.021, 0.16), 0.14, 0.28),
            0.001,
        )
        bpy.ops.object.text_add(
            location=(0, y + side * 0.012, z - 0.001), rotation=(pi / 2, 0, pi if not front else 0)
        )
        plate = bpy.context.object
        plate.name = "Plate_Type"
        plate.data.body = "GOLF   •   IV"
        plate.data.align_x = "CENTER"
        plate.data.align_y = "CENTER"
        plate.data.size = 0.073
        plate.data.extrude = 0.0006
        plate.data.materials.append(rubber)
        bpy.ops.object.convert(target="MESH")
        parts.append(plate)
    bpy.context.view_layer.update()
    for o in parts:
        o.matrix_world = (
            Matrix.Translation((0, 0, 0.048)) @ Matrix.Diagonal((1.029, 1, 1.03, 1)) @ o.matrix_world
        )
    parts.extend(wheels.wheel_set(material))
    parts.extend(wipers.build(material))
    return parts
