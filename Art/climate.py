"""Golf 1J centre stack, manual A/C variant per VW SSP 200, p. 58.

Millimetres in driver-facing coordinates (+x right in the image, +y into
the cabin). The audio bay from z=619 to z=729 is reserved for the Sony.
"""

from math import cos, sin, pi, tau, radians, hypot

import bpy
import vents
import switch_bank
import seat_switch
from finishes import grain


def _point(x, y, z):
    return (-x / 1000, y / 1000, z / 1000)


class _Stack:
    def __init__(self, material, box):
        self.parts = []
        self.box = box
        self.prints = {}
        self.dark = material("HVAC_Recess", (0.002, 0.0025, 0.003), 0, 0.66)
        self.abs = material("HVAC_Anthracite", (0.019, 0.021, 0.024), 0, 0.42)
        self.soft = material("HVAC_SoftTouch", (0.034, 0.038, 0.041), 0.03, 0.47)
        self.grip = material("HVAC_Rubber", (0.011, 0.012, 0.014), 0.01, 0.53)
        self.satin = material("HVAC_Satin", (0.146, 0.155, 0.171), 0.79, 0.29)
        self.red = material("HVAC_RedCap", (0.39, 0.009, 0.004), 0.06, 0.31)
        self.white = material("HVAC_Ivory", (0.83, 0.863, 0.856), 0.06, 0.42)
        self.hot = material("HVAC_Hot", (0.95, 0.021, 0.009), 0.04, 0.32)
        self.cold = material("HVAC_Cold", (0.025, 0.142, 0.97), 0.04, 0.33)
        self.pilot = material("HVAC_LED", (1, 0.225, 0.006), 0, 0.25)
        for mat, brightness in ((self.white, 0.09), (self.hot, 0.5), (self.cold, 0.65), (self.pilot, 2)):
            p = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
            p.inputs["Emission Color"].default_value = p.inputs["Base Color"].default_value
            p.inputs["Emission Strength"].default_value = brightness
        for mat in (self.soft, self.grip):
            p = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
            grain(mat, 1300, 0.17, 0.000065, p.inputs["Normal"])

    def block(self, tag, center, size, mat, radius=1, angle=0):
        obj = self.box(
            "Cabin_" + tag,
            _point(*center),
            tuple(v * 0.001 for v in size),
            mat,
            min(radius, min(size) * 0.49) * 0.001,
        )
        obj.rotation_euler.y = -angle
        if obj.modifiers:
            obj.modifiers[0].harden_normals = True
        self.parts.append(obj)
        return obj

    def mesh(self, tag, verts, faces, mat, origin=(0, 0, 0)):
        data = bpy.data.meshes.new("Cabin_" + tag + "Surface")
        data.from_pydata(verts, [], faces)
        data.materials.append(mat)
        data.update()
        obj = bpy.data.objects.new("Cabin_" + tag, data)
        bpy.context.collection.objects.link(obj)
        obj.location = origin
        self.parts.append(obj)
        return obj

    def dial(self, tag, x, z, profile, mat, rib=False):
        # Contoured concentric surfaces. Profiles run from skirt to centre.
        count = 192 if rib else 96
        points, faces = [], []
        for j, (r, y) in enumerate(profile):
            for i in range(count):
                a = tau * i / count
                radius = r + (0.32 if rib and i % 3 == 1 and 0 < j < len(profile) - 2 else 0)
                points.append(_point(radius * sin(a), y + 393, radius * cos(a)))
                if j:
                    v, w = j * count + i, j * count + (i + 1) % count
                    faces.append((v - count, v, w, w - count))
        obj = self.mesh(tag, points, faces, mat, _point(x, -393, z))
        for p in obj.data.polygons:
            p.use_smooth = not rib
        return obj

    def stroke(self, coords, y, width=0.7, mat=None):
        mat = mat or self.white
        # Keep print meshes on the physical part they belong to. This also
        # keeps the Sony bay clear in each object's local bounds.
        region = "Controls" if coords[0][1] < 619 else "Switches"
        verts, faces = self.prints.setdefault((region, mat), ([], []))
        for (x, z), (a, b) in zip(coords, coords[1:]):
            scale = width / (2 * max(0.001, hypot(a - x, b - z)))
            dx, dz = (a - x) * scale, (b - z) * scale
            i = len(verts)
            for u, v in [
                (x - dx + dz, z - dz - dx),
                (a + dx + dz, b + dz - dx),
                (a + dx - dz, b + dz + dx),
                (x - dx - dz, z - dz + dx),
            ]:
                verts.append(_point(u, y, v))
            faces.append((i, i + 1, i + 2, i + 3))

    def text(self, tag, label, x, y, z, size):
        font = bpy.data.curves.new("ClimateLabel", "FONT")
        font.body = label
        font.align_x = "CENTER"
        font.align_y = "CENTER"
        font.size = size * 0.001
        font.extrude = 0.000055
        font.resolution_u = 4
        obj = bpy.data.objects.new("Cabin_" + tag, font)
        bpy.context.collection.objects.link(obj)
        obj.location = _point(x, y, z)
        obj.rotation_euler = (pi / 2, 0, pi)
        depsgraph = bpy.context.evaluated_depsgraph_get()
        data = bpy.data.meshes.new_from_object(obj.evaluated_get(depsgraph))
        data.materials.append(self.white)
        label_obj = bpy.data.objects.new("Cabin_" + tag + "Type", data)
        label_obj.matrix_world = obj.matrix_world.copy()
        bpy.context.collection.objects.link(label_obj)
        self.parts.append(label_obj)
        bpy.data.objects.remove(obj, do_unlink=True)
        bpy.data.curves.remove(font)

    def cup_holder(self):
        self.block("CupFrame", (0, -402, 747), (193, 21, 30), self.dark, 1.2)
        self.block("CupLid", (0, -394, 747), (188, 12, 27), self.abs, 0.8)
        self.stroke([(-4, 751), (-3, 743), (3, 743), (4, 751), (-4, 751)], -387.86, 0.75)
        self.stroke([(4, 749), (6, 749), (6, 746), (4, 746)], -387.84, 0.6)
        self.stroke([(-5, 741), (5, 741)], -387.86, 0.6)

    def controls(self):
        self.block("ClimateFrame", (0, -401, 562), (196, 21, 106), self.dark, 5)
        self.block("ClimateFascia", (0, -394, 562), (191, 12, 101), self.soft, 3)
        z = 575
        for tag, x, angle in [("Temperature", -62, -0.52), ("Fan", 0, -0.96), ("Direction", 62, 0.88)]:
            self.dial(tag + "Socket", x, z, [(22, -389), (22, -387.6), (21, -386.8), (15, -386.8)], self.dark)
            self.dial(tag + "Bezel", x, z, [(20, -387), (19.7, -385.4), (18.7, -385), (18, -385)], self.satin)
            self.dial(
                tag + "Dial",
                x,
                z,
                [(18, -386), (18.5, -384), (18, -376), (17, -374), (14, -373), (1, -373)],
                self.grip,
                True,
            )
            self.block(tag + "Grip", (x, -371, z), (9, 9, 33), self.abs, 4, angle)
            self.block(
                tag + "Index",
                (x + 12 * sin(angle), -366.45, z + 12 * cos(angle)),
                (1.7, 0.6, 5),
                self.white,
                0.28,
                angle,
            )
        for i in range(39):
            a = radians(-131 + i * 262 / 38)
            self.stroke(
                [(-62 + r * sin(a), z + r * cos(a)) for r in (24, 27)],
                -387.8,
                1.43,
                self.cold if i < 19 else self.hot if i > 19 else self.white,
            )
        for i in range(5):
            a = radians(-110 + 55 * i)
            self.text("FanSpeed", str(i), 26 * sin(a), -387.83, z + 26 * cos(a), 8.6)
        # Demister plus three distribution symbols around the air-direction dial.
        self.stroke([(56, 603), (59, 596), (65, 596), (68, 603), (62, 604), (56, 603)], -387.87, 0.67)
        for x in (60, 62, 64):
            self.stroke([(x, 597), (x, 601)], -387.86, 0.62)
        for x, h, direction in [(36, 574, 1), (62, 548, -1), (88, 574, 0)]:
            self.stroke(
                [(x - 4 + 1.3 * cos(k * tau / 12), h + 4 + 1.3 * sin(k * tau / 12)) for k in range(13)],
                -387.85,
                0.85,
            )
            self.stroke([(x - 4, h + 1.4), (x - 3, h - 2), (x, h - 2), (x + 2, h - 5)], -387.85, 1.25)
            if direction >= 0:
                self.stroke([(x + 6, h + 2), (x, h + 2), (x + 2, h + 4)], -387.85, 0.87)
                self.stroke([(x, h + 2), (x + 2, h)], -387.85, 0.87)
            if direction <= 0:
                self.stroke([(x + 6, h + 0.5), (x + 6, h - 4), (x + 4, h - 2)], -387.85, 0.87)
                self.stroke([(x + 6, h - 4), (x + 8, h - 2)], -387.85, 0.87)
        for x in (-23, 23):
            self.block("ModeSocket", (x, -388, 528), (45, 6, 21), self.dark, 2)
            self.block("ModeButton", (x, -384, 528), (42, 8, 18), self.abs, 2.6)
            self.block("ModeLight", (x, -379.8, 534), (8, 0.7, 1.2), self.pilot if x < 0 else self.grip, 0.3)
        self.text("Compressor", "AC", -23, -379.86, 526.6, 10.3)
        self.stroke(
            [
                (12, 524),
                (12, 527),
                (16, 528),
                (20, 531),
                (28, 531),
                (32, 527),
                (34, 526),
                (34, 524),
                (12, 524),
            ],
            -379.86,
            0.68,
        )
        self.stroke([(20, 526), (26, 526), (28, 528), (25, 529), (21, 529), (22, 528)], -379.86, 0.62)

    def finish(self):
        for (region, mat), (points, faces) in self.prints.items():
            self.mesh("ClimatePrint" + region + mat.name, points, faces, mat)
        bpy.context.view_layer.update()
        return self.parts


def build(material, box):
    stack = _Stack(material, box)
    vents.center(stack)
    switch_bank.build(stack, material)
    seat_switch.build(stack)
    stack.cup_holder()
    base = len(stack.parts)
    stack.controls()
    parts = stack.finish()
    for part in parts[base:]:
        if not part.name.startswith("Cabin_ClimatePrintSwitches"):
            part.name = "Cabin_Manual_" + part.name.removeprefix("Cabin_")
    return parts
