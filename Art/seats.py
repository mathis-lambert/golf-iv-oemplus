"""Recaro-style front seats. Local sections in mm, final pivots in chassis metres."""

from math import cos, sin, tau
import bpy
from mathutils import Vector
from cabin import _Cabin, _pivot, _rounded
from wheels import geometry


def sections(controls, steps=4):
    """Catmull-Rom interpolation through measured profile landmarks."""
    rows = []
    for i, b in enumerate(controls[:-1]):
        a, c, d = controls[max(0, i - 1)], controls[i + 1], controls[min(i + 2, len(controls) - 1)]
        for k in range(steps):
            t = k / steps
            rows.append(
                tuple(
                    q + 0.5 * t * ((r - p) + t * ((2 * p - 5 * q + 4 * r - s) + t * (3 * (q - r) + s - p)))
                    for p, q, r, s in zip(a, b, c, d)
                )
            )
    return rows + [controls[-1]]


def jacquard(mat):
    tree = mat.node_tree
    bsdf = next(n for n in tree.nodes if n.type == "BSDF_PRINCIPLED")
    coord = tree.nodes.new("ShaderNodeTexCoord")
    mapping = tree.nodes.new("ShaderNodeMapping")
    mapping.inputs["Rotation"].default_value[2] = 0.72
    mapping.inputs["Scale"].default_value = (1, 1.04, 1)
    checker = tree.nodes.new("ShaderNodeTexChecker")
    checker.inputs["Scale"].default_value = 431
    checker.inputs["Color1"].default_value = (0.013, 0.029, 0.074, 1)
    checker.inputs["Color2"].default_value = (0.03, 0.116, 0.386, 1)
    bsdf.inputs["Sheen Weight"].default_value = 0.17
    tree.links.new(coord.outputs["UV"], mapping.inputs["Vector"])
    tree.links.new(mapping.outputs[0], checker.inputs["Vector"])
    tree.links.new(checker.outputs["Color"], bsdf.inputs["Base Color"])
    bump = tree.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.35
    bump.inputs["Distance"].default_value = 0.00016
    tree.links.new(checker.outputs["Fac"], bump.inputs["Height"])
    tree.links.new(bsdf.inputs["Normal"].links[0].from_socket, bump.inputs["Normal"])
    tree.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])


def weave(obj, rows):
    # Unwrap using the arc length on both axes to preserve the check pitch.
    layer = obj.data.uv_layers.new(name="st")
    pos = 0.0
    coords = []
    n = len(rows[0])
    for i, row in enumerate(rows):
        if i:
            pos += (Vector(row[n // 4]) - Vector(rows[i - 1][n // 4])).length
        width = [0.0]
        for a, b in zip(row, row[1:]):
            width.append(width[-1] + (Vector(a) - Vector(b)).length)
        coords.extend((u - width[n // 4], pos) for u in width)
    for loop in obj.data.loops:
        layer.data[loop.index].uv = coords[loop.vertex_index]
    # End caps require planar coordinates. Their perimeter is a single U row.
    for polygon in obj.data.polygons:
        if len(polygon.vertices) <= 4:
            continue
        for index in polygon.loop_indices:
            vertex = obj.data.vertices[obj.data.loops[index].vertex_index]
            layer.data[index].uv = (vertex.co.x, vertex.co.z)


def velour(mat):
    tree = mat.node_tree
    bsdf = next(n for n in tree.nodes if n.type == "BSDF_PRINCIPLED")
    coord = tree.nodes.new("ShaderNodeTexCoord")
    fibre = tree.nodes.new("ShaderNodeTexNoise")
    fibre.inputs["Scale"].default_value = 885
    fibre.inputs["Detail"].default_value = 1.8
    shades = tree.nodes.new("ShaderNodeValToRGB")
    ramp = shades.color_ramp
    ramp.elements[0].position, ramp.elements[0].color = 0.24, (0.004, 0.005, 0.006, 1)
    ramp.elements[1].position, ramp.elements[1].color = 0.76, (0.048, 0.051, 0.056, 1)
    tree.links.new(coord.outputs["Object"], fibre.inputs["Vector"])
    tree.links.new(fibre.outputs["Fac"], shades.inputs["Fac"])
    tree.links.new(shades.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Sheen Weight"].default_value = 0.115


class Seat:
    def __init__(self, cabin, side, stitch, piping):
        self.c = cabin
        self.side = side
        self.x = side * 0.343
        self.tag = "SeatLeft" if side == 1 else "SeatRight"
        self.hinge = (self.x, 0.368, 0.433)
        self.base = (self.x, 0.155, 0.352)
        self.stitch = stitch
        self.piping = piping

    def pt(self, x, y, z):
        return (self.x + x * 0.001, y * 0.001, z * 0.001)

    def stitching(self, tag, path, pivot):
        # Each thread follows a short arch, rising out of the fabric and diving back in.
        verts, faces = [], []
        distance = 0
        for a, b in zip(path, path[1:]):
            a, b = Vector(a), Vector(b)
            if (b - a).length < 0.0001:
                continue
            t = (b - a).normalized()
            u = t.orthogonal().normalized()
            v = u.cross(t)
            while distance < (b - a).length:
                center = a + t * distance
                start = len(verts)
                for i, (d, r) in enumerate(
                    [(-0.0014, 0.00014), (-0.0008, 0.00034), (0.0008, 0.00034), (0.0014, 0.00014)]
                ):
                    for j in range(5):
                        verts.append(center + t * d + (u * cos(j * tau / 5) + v * sin(j * tau / 5)) * r)
                        if i:
                            m = start + i * 5 + j
                            n = start + i * 5 + (j + 1) % 5
                            faces.append((m, n, n - 5, m - 5))
                distance += 0.0038
            distance -= (b - a).length
        obj = geometry("Cabin_" + self.tag + tag, verts, faces, self.stitch)
        self.c.parts.append(_pivot(obj, pivot))

    def insert(self, tag, curves, back=False):
        # Cushion and back padding use the same local cross-section. V is the
        # upholstered face, U is longitudinal, so seams follow the inclinations.
        pivot = self.hinge if back else self.base
        rows = []
        for u, v, w, depth in sections(curves):
            row = []
            for j in range(56):
                t = j * tau / 56
                f = _rounded(cos(t), 0.45)
                e = _rounded(sin(t), 0.39)
                r = v + depth * (e - 1) / 2 - 2 * f**4 + 1.1 * (1 - f * f)
                if back:
                    row.append(self.pt(w * f, -r, u - 6 * f * f))
                else:
                    row.append(self.pt(w * f, u + 3 * f * f, r))
            rows.append(row)
        panel = self.c.surface(self.tag + tag, rows, self.c.fabric, pivot)
        weave(panel, rows)

    def thigh(self, hand):
        path, outer = [], []
        for y, w, z, base in sections(
            [
                (-65, 8, 454, 431),
                (-59, 26, 477, 411),
                (-36, 39, 494, 395),
                (8, 44, 505, 391),
                (66, 47, 520, 389),
                (127, 48, 530, 386),
                (175, 47, 524, 385),
                (233, 44, 505, 384),
                (294, 39, 480, 382),
                (361, 32, 461, 384),
                (401, 14, 432, 398),
            ]
        ):
            row = []
            h = z - base
            for f, e in sections(
                [
                    (-0.98, 0.12),
                    (-1, 0.40),
                    (-0.97, 0.68),
                    (-0.82, 0.81),
                    (-0.54, 0.92),
                    (-0.16, 0.986),
                    (0.20, 1),
                    (0.48, 0.975),
                    (0.67, 0.931),
                    (0.76, 0.902),
                    (0.807, 0.896),
                    (0.89, 0.844),
                    (0.98, 0.70),
                    (1, 0.42),
                    (0.96, 0.156),
                    (0.76, 0.047),
                    (0, 0),
                    (-0.75, 0.034),
                ],
                2,
            ):
                row.append(self.pt(hand * (182 + w * f + 6 * (1 - e)), y, base + h * e))
            path.append(row)
            outer.append(row[18])
        self.c.surface(self.tag + "Thigh", path, self.c.trim, self.base)
        self.c.tube(self.tag + "ThighWelt", outer, 0.00077, self.piping, self.base)
        self.stitching("ThighStitches", [r[19] for r in path], self.base)

    def cushion(self):
        self.insert(
            "CushionKnee",
            [
                (-77, 457, 120, 23),
                (-75, 469, 135, 49),
                (-68, 484, 143, 79),
                (-56, 493, 146, 91),
                (-32, 498, 146, 99),
                (4, 497, 146, 101),
                (35, 493, 146, 99),
                (44, 490, 145, 98),
                (47, 478, 140, 80),
            ],
        )
        self.insert(
            "Cushion",
            [
                (47, 478, 141, 72),
                (50, 488, 145, 86),
                (64, 489, 145, 94),
                (121, 478, 143, 86),
                (196, 463, 143, 73),
                (245, 457, 145, 66),
                (274, 455, 145, 65),
                (279, 453, 145, 65),
                (283, 456, 145, 65),
                (320, 458, 145, 67),
                (368, 456, 145, 64),
                (381, 445, 134, 49),
            ],
        )
        for hand in [-1, 1]:
            self.thigh(hand)

    def bolster(self, hand):
        rows, seam = [], []
        for z, inner, outer, front, rear in sections(
            [
                (436, 137, 187, 309, 430),
                (458, 131, 208, 269, 448),
                (500, 130, 218, 237, 461),
                (553, 123, 229, 202, 478),
                (608, 122, 236, 184, 488),
                (671, 126, 236, 188, 501),
                (716, 129, 231, 211, 509),
                (750, 130, 218, 253, 517),
                (787, 132, 205, 296, 523),
                (844, 130, 188, 334, 537),
                (913, 128, 169, 366, 551),
                (953, 126, 154, 390, 544),
                (964, 130, 140, 425, 512),
            ]
        ):
            width = outer - inner
            depth = rear - front
            row = []
            for u, v in sections(
                [
                    (0, 0.72),
                    (0.005, 0.62),
                    (0.017, 0.52),
                    (0.047, 0.395),
                    (0.14, 0.258),
                    (0.321, 0.135),
                    (0.518, 0.052),
                    (0.66, 0.011),
                    (0.72, 0.003),
                    (0.75, 0.004),
                    (0.782, 0),
                    (0.851, 0.019),
                    (0.908, 0.087),
                    (0.977, 0.255),
                    (1, 0.486),
                    (0.97, 0.736),
                    (0.86, 0.894),
                    (0.688, 0.966),
                    (0.419, 0.997),
                    (0.14, 0.97),
                ],
                2,
            ):
                # Longer face at the ribs, rolled inward at the shoulder.
                row.append(self.pt(hand * (inner + width * u), front + depth * v, z))
            rows.append(row)
            seam.append(row[18])
        self.c.surface(self.tag + "Bolster", rows, self.c.trim, self.hinge)
        self.c.tube(self.tag + "Welt", seam, 0.00079, self.piping, self.hinge)
        self.stitching("Stitches", [r[20] for r in rows], self.hinge)
        self.c.tube(self.tag + "BolsterJoin", rows[28][4:19], 0.00052, self.piping, self.hinge)

    def embroidery(self, shell):
        # The wordmark follows the front plane of the shoulder panel.
        curve = bpy.data.curves.new("SeatEmbroidery", "FONT")
        curve.body = "RECARO"
        curve.align_x = curve.align_y = "CENTER"
        curve.size = 0.0142
        curve.space_character = 0.94
        curve.extrude = 0.00025
        curve.offset = 0.00026
        curve.resolution_u = 4
        text = bpy.data.objects.new("Lettering", curve)
        bpy.context.collection.objects.link(text)
        mesh = bpy.data.meshes.new_from_object(text.evaluated_get(bpy.context.evaluated_depsgraph_get()))
        bpy.data.objects.remove(text, do_unlink=True)
        bpy.data.curves.remove(curve)
        for v in mesh.vertices:
            x, y, z = v.co
            origin = Vector((self.x + x, 0.28, 0.862 + y)) - shell.location
            hit, point, _, _ = shell.ray_cast(origin, (0, 1, 0))
            assert hit, "Embroidery must land on the upper seat pad"
            v.co = point + shell.location - Vector((0, 0.00036 + z, 0))
        mesh.materials.append(self.stitch)
        obj = bpy.data.objects.new("Cabin_" + self.tag + "Embroidery", mesh)
        bpy.context.collection.objects.link(obj)
        self.c.parts.append(_pivot(obj, self.hinge))

    def back(self):
        # Tailored shell wraps around the central insert and extends into a
        # broad, dark shoulder panel below the recessed headrest.
        profiles = sections(
            [
                (426, 372, 179, 54),
                (463, 382, 202, 66),
                (519, 403, 203, 62),
                (640, 427, 205, 63),
                (730, 452, 191, 62),
                (785, 462, 172, 64),
                (819, 465, 159, 79),
                (837, 460, 149, 92),
                (865, 464, 144, 97),
                (914, 474, 138, 88),
                (928, 479, 132, 78),
                (937, 483, 125, 62),
                (939, 486, 99, 49),
                (940, 487, 70, 23),
            ]
        )
        shell = self.c.upholstery(
            self.tag,
            [(self.x, y * 0.001, z * 0.001, w * 0.001, d * 0.001) for z, y, w, d in profiles],
            self.c.trim,
            self.hinge,
        )
        self.insert(
            "Insert",
            [
                (449, -312, 124, 39),
                (466, -286, 135, 74),
                (504, -261, 138, 102),
                (553, -262, 137, 105),
                (619, -285, 136, 97),
                (675, -312, 136, 89),
                (704, -318, 136, 87),
                (710, -321, 136, 87),
                (716, -319, 136, 89),
                (766, -331, 135, 90),
                (815, -347, 135, 79),
                (834, -355, 134, 77),
                (838, -360, 134, 67),
                (839, -375, 133, 54),
            ],
            True,
        )
        for hand in (-1, 1):
            self.bolster(hand)
        self.embroidery(shell)
        self.headrest()

    def headrest(self):
        pivot = (self.x, 0.464, 0.948)
        for hand in (-1, 1):
            self.c.tube(
                self.tag + "HeadrestPost",
                [self.pt(hand * 71, 468, 902), self.pt(hand * 71, 482, 1030)],
                0.006,
                self.c.alloy,
                pivot,
            )
        rows = []
        for z, y, width, depth in sections(
            [
                (934, 470, 97, 32),
                (940, 468, 120, 54),
                (958, 465, 129, 66),
                (1008, 467, 133, 72),
                (1055, 473, 127, 69),
                (1088, 480, 116, 61),
                (1106, 486, 99, 47),
                (1116, 489, 76, 32),
                (1119, 490, 48, 20),
                (1120, 490, 22, 10),
            ]
        ):
            rows.append(
                [
                    self.pt(
                        width * _rounded(cos(i * tau / 56), 0.63),
                        y + depth * _rounded(sin(i * tau / 56), 0.68),
                        z,
                    )
                    for i in range(56)
                ]
            )
        self.c.surface(self.tag + "Headrest", rows, self.c.trim, pivot)
        for j in (36, 48):
            path = [r[j] for r in rows[:-7]]
            self.c.tube(self.tag + "HeadrestSeam", path, 0.00073, self.piping, pivot)

    def hardware(self):
        for hand in (-1, 1):
            self.c.bar(self.tag + "Rail", self.pt(153 * hand, 202, 304), (0.034, 0.493, 0.044), self.c.black)
            self.c.bar(
                self.tag + "RailInsert", self.pt(153 * hand, 188, 324), (0.023, 0.443, 0.013), self.c.alloy
            )
        self.c.bar(self.tag + "Frame", self.pt(0, 198, 366), (0.435, 0.45, 0.095), self.c.black, 0.033)
        self.c.bar(
            self.tag + "FrameSkirt",
            self.pt(self.side * 207, 171, 383),
            (0.035, 0.387, 0.058),
            self.c.black,
            0.014,
        )
        self.c.bar(
            self.tag + "FrameLever",
            self.pt(self.side * 225, 128, 382),
            (0.019, 0.151, 0.03),
            self.c.dash,
            0.009,
            -0.15,
        )
        ring = []
        for x, r in [(207, 34), (221, 40), (231, 40), (235, 37), (236, 31), (239, 30), (240, 24)]:
            ring.append(
                [
                    self.pt(
                        self.side * x,
                        370 + (r - (j % 2)) * cos(j * tau / 96),
                        426 + (r - (j % 2)) * sin(j * tau / 96),
                    )
                    for j in range(96)
                ]
            )
        self.c.surface(self.tag + "FrameAdjuster", ring, self.c.black, self.pt(self.side * 225, 370, 426))
        # Pull hoop below the front pad and exposed slide end stops.
        self.c.tube(
            self.tag + "RailLever",
            [
                self.pt(x, y, z)
                for x, y, z in [
                    (-92, 34, 356),
                    (-90, -44, 353),
                    (-82, -57, 351),
                    (-64, -60, 352),
                    (64, -60, 352),
                    (82, -57, 351),
                    (90, -44, 353),
                    (92, 34, 356),
                ]
            ],
            0.0046,
            self.c.black,
            self.base,
        )
        self.c.bar(self.tag + "FrameGrip", self.pt(0, -60, 352), (0.117, 0.024, 0.021), self.c.dash, 0.009)
        for hand in (-1, 1):
            self.c.bar(
                self.tag + "RailCap", self.pt(153 * hand, -31, 306), (0.038, 0.044, 0.05), self.c.black, 0.008
            )
        x = self.side * 0.105
        self.c.bar(self.tag + "Buckle", (x, 0.265, 0.502), (0.031, 0.057, 0.082), self.c.black, 0.008, 0.34)
        self.c.bar(self.tag + "BuckleSlot", (x, 0.252, 0.541), (0.021, 0.042, 0.005), self.c.dash, 0.002, 0.34)
        self.c.bar(self.tag + "Release", (x, 0.242, 0.548), (0.025, 0.025, 0.01), self.c.release, 0.003, 0.34)


def build(material, box):
    cabin = _Cabin(material, box)
    jacquard(cabin.fabric)
    velour(cabin.trim)
    stitch = material("Cabin_SeatThread", (0.07, 0.17, 0.4), 0, 0.8)
    piping = material("Cabin_SeatWelt", (0.01, 0.012, 0.018), 0, 0.71)
    for side in (-1, 1):
        seat = Seat(cabin, side, stitch, piping)
        seat.cushion()
        seat.back()
        seat.hardware()
    return cabin.parts
