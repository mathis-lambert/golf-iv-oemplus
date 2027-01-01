"""Original left-hand-drive Golf 1J interior study, metres in final chassis space.

Forward = -Y. Named mesh parts are unparented for the assembly script. Seat backs,
visors and steering pieces have origins at their intended pivots.
"""

from math import copysign, cos, pi, sin, tau

import bpy
from mathutils import Vector

from finishes import grain
from wheels import geometry


def _rounded(t, exponent=0.56):
    return copysign(abs(t) ** exponent, t)


def _pivot(obj, point):
    """Relocate a local mesh origin without changing the assembled shape."""
    pivot = Vector(point)
    delta = obj.location - pivot
    for v in obj.data.vertices:
        v.co += delta
    obj.location = pivot
    return obj


class _Cabin:
    def __init__(self, material, box):
        self.parts = []
        self._box = box
        self.material = material

        def textile(name, color, roughness, scale, strength, sheen):
            mat = material("Cabin_" + name, color, 0, roughness)
            p = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
            p.inputs["Sheen Weight"].default_value = sheen
            grain(mat, scale, strength, 0.00024, p.inputs["Normal"])
            return mat

        self.fabric = textile("Jacquard", (0.014, 0.061, 0.197), 0.84, 750, 0.38, 0.32)
        self.trim = textile("Anthracite", (0.02, 0.021, 0.024), 0.76, 630, 0.35, 0.22)
        self.headlining = textile("Headlining", (0.338, 0.33, 0.319), 0.87, 510, 0.29, 0.16)
        self.leather = textile("Leather", (0.014, 0.016, 0.018), 0.44, 820, 0.24, 0.10)
        self.dash = textile("SoftTouch", (0.026, 0.029, 0.031), 0.58, 640, 0.33, 0.05)
        self.carpet = textile("Carpet", (0.012, 0.012, 0.014), 0.95, 445, 0.63, 0.19)
        self.black = material("Cabin_ABS", (0.006, 0.007, 0.009), 0.04, 0.52)
        self.alloy = material("Cabin_Nickel", (0.44, 0.46, 0.48), 0.91, 0.25)
        self.release = material("Cabin_Release", (0.51, 0.012, 0.005), 0.02, 0.34)
        self.lens = material("Cabin_Lens", (0.09, 0.12, 0.17), 0.4, 0.11)

    def bar(self, name, center, size, mat, radius=0.005, tilt=0):
        obj = self._box("Cabin_" + name, center, size, mat, min(radius, min(size) * 0.495))
        if obj.modifiers:
            obj.modifiers[0].segments = 5
            obj.modifiers[0].harden_normals = True
        obj.rotation_euler.x = tilt
        self.parts.append(obj)
        return obj

    def surface(self, name, rows, mat, pivot, loop=False):
        count = len(rows[0])
        verts = [point for row in rows for point in row]
        faces = []
        for i in range(len(rows) if loop else len(rows) - 1):
            a, b = i * count, (i + 1) % len(rows) * count
            for j in range(count):
                k = (j + 1) % count
                faces.append((a + j, a + k, b + k, b + j))
        if not loop:
            faces += [tuple(range(count)), tuple(range(len(verts) - count, len(verts)))]
        obj = geometry("Cabin_" + name, verts, faces, mat)
        self.parts.append(_pivot(obj, pivot))
        return obj

    def upholstery(self, name, profile, mat, pivot=None):
        """Loft horizontal superellipse sections (x, y, z, half width, half depth)."""
        rows = []
        for x, y, z, w, d in profile:
            rows.append(
                [
                    (x + w * _rounded(cos(i * tau / 32)), y + d * _rounded(sin(i * tau / 32)), z)
                    for i in range(32)
                ]
            )
        return self.surface(name, rows, mat, pivot or profile[0][:3])

    def tube(self, name, points, radius, mat, pivot=None):
        path = [Vector(p) for p in points]
        rows = []
        tangent = (path[1] - path[0]).normalized()
        normal = tangent.orthogonal().normalized()
        for i, p in enumerate(path):
            tangent = (path[min(len(path) - 1, i + 1)] - path[max(0, i - 1)]).normalized()
            binormal = tangent.cross(normal).normalized()
            normal = binormal.cross(tangent)
            rows.append(
                [p + radius * (normal * cos(k * tau / 12) + binormal * sin(k * tau / 12)) for k in range(12)]
            )
        return self.surface(name, rows, mat, pivot or points[0])

    def headrest(self, tag, x, y, z, scale=1):
        for side in (-1, 1):
            px = x + side * 0.071 * scale
            self.tube(tag + "Post", [(px, y, z - 0.083), (px, y + 0.009, z + 0.026)], 0.006, self.alloy)
            self.tube(
                tag + "Guide", [(px, y + 0.002, z - 0.064), (px, y + 0.003, z - 0.049)], 0.013, self.black
            )
        sections = [
            (-0.012, 0.003, 0.088, 0.023),
            (-0.005, 0.005, 0.111, 0.049),
            (0.013, 0.008, 0.127, 0.062),
            (0.049, 0.008, 0.132, 0.066),
            (0.115, 0.022, 0.124, 0.061),
            (0.141, 0.026, 0.115, 0.052),
            (0.155, 0.028, 0.094, 0.038),
            (0.161, 0.028, 0.06, 0.021),
        ]
        self.upholstery(
            tag,
            [(x, y + dy, z + dz * scale, w * scale, d * scale) for dz, dy, w, d in sections],
            self.trim,
            (x, y, z),
        )
        for sign in (-1, 1):
            seam = []
            for dz, dy, w, d in sections:
                seam.append((x + sign * w * 0.83 * scale, y + dy - d * 0.825 * scale, z + dz * scale))
            self.tube(tag + "Piping", seam, 0.0013, self.fabric)

    def rear_seats(self):
        self.upholstery(
            "RearSeatBase",
            [
                (0, 0.911, 0.391, 0.577, 0.194),
                (0, 0.912, 0.45, 0.632, 0.214),
                (0, 0.921, 0.492, 0.61, 0.201),
                (0, 0.927, 0.504, 0.529, 0.178),
            ],
            self.trim,
        )
        for tag, x, width in [("Left", 0.406, 0.211), ("Right", -0.21, 0.399)]:
            self.upholstery(
                "RearSeat" + tag,
                [
                    (x, 1.08, 0.46, width - 0.026, 0.043),
                    (x, 1.087, 0.51, width, 0.065),
                    (x, 1.159, 0.788, width, 0.065),
                    (x, 1.204, 0.927, width - 0.014, 0.066),
                    (x, 1.22, 0.954, width - 0.037, 0.031),
                ],
                self.trim,
            )
        for tag, side in [("Left", 1), ("Right", -1)]:
            x = 0.367 * side
            self.headrest("RearHeadrest" + tag, x, 1.203, 1.004, 0.86)
            self.upholstery(
                "RearSeatInsert" + tag,
                [
                    (x, 1.029, 0.51, 0.153, 0.032),
                    (x, 1.062, 0.656, 0.164, 0.053),
                    (x, 1.131, 0.874, 0.163, 0.039),
                    (x, 1.145, 0.909, 0.151, 0.021),
                ],
                self.fabric,
            )
        self.bar("ParcelShelf", (0, 1.439, 0.922), (1.135, 0.391, 0.035), self.carpet, 0.014)

    def steering(self):
        hub = Vector((0.343, -0.193, 0.767))
        up = Vector((0, -0.36, 0.933))
        axis = Vector((0, 0.933, 0.36))

        def local(x, z, offset=0):
            return hub + Vector((x, 0, 0)) + up * z + axis * offset

        self.tube("Column", [local(0, 0, -0.32), local(0, 0, -0.02)], 0.063, self.black)
        import stalks

        self.parts.extend(stalks.build(self.material, self._box))
        _SteeringWheel(self, hub).build()

    def tunnel(self):
        self.bar("CarpetFirewall", (0, -0.606, 0.403), (1.322, 0.052, 0.319), self.carpet)

    def overhead(self):
        self.upholstery(
            "Headliner",
            [
                (0, 0.524, 1.321, 0.498, 0.736),
                (0, 0.527, 1.341, 0.528, 0.777),
                (0, 0.531, 1.36, 0.431, 0.694),
            ],
            self.headlining,
        )
        self.bar("MapLamp", (0, -0.158, 1.306), (0.158, 0.129, 0.033), self.headlining, 0.012)
        self.bar("MapLens", (0, -0.156, 1.286), (0.116, 0.088, 0.012), self.lens)
        for tag, side in [("Left", 1), ("Right", -1)]:
            x = side * 0.325
            self.tube(
                "Visor" + tag + "Hinge",
                [(x - 0.159, -0.23, 1.293), (x + 0.159, -0.23, 1.293)],
                0.007,
                self.black,
            )
            visor = self.bar("Visor" + tag, (x, -0.149, 1.292), (0.344, 0.171, 0.025), self.headlining, 0.012)
            _pivot(visor, (x, -0.23, 1.292))
            self.tube(
                "Grab" + tag,
                [
                    (side * 0.517, 0.315, 1.323),
                    (side * 0.502, 0.289, 1.292),
                    (side * 0.502, 0.131, 1.292),
                    (side * 0.517, 0.11, 1.323),
                ],
                0.011,
                self.headlining,
            )


def build(material, box):
    cabin = _Cabin(material, box)
    cabin.bar("Floor", (0, 0.226, 0.255), (1.331, 1.86, 0.049), cabin.carpet)
    cabin.rear_seats()
    cabin.tunnel()
    cabin.steering()
    cabin.overhead()
    bpy.context.view_layer.update()
    return cabin.parts


class _SteeringWheel:
    """Four-spoke moulding. All components pivot on the same inclined steering axis."""

    def __init__(self, cabin, hub):
        self.cabin = cabin
        self.hub = hub
        self.up = Vector((0, -0.36, 0.933)).normalized()
        self.axis = Vector((0, 0.933, 0.36)).normalized()
        self.leather = cabin.leather.copy()
        self.leather.name = "Cabin_WheelNappa"
        self.cover = cabin.dash.copy()
        self.cover.name = "Cabin_WheelAirbagSkin"
        self.thread = cabin.fabric.copy()
        self.thread.name = "Cabin_WheelThread"
        self.chrome = cabin.alloy.copy()
        self.chrome.name = "Cabin_WheelChrome"
        for mat, color, rough in [
            (self.leather, (0.012, 0.012, 0.013), 0.48),
            (self.cover, (0.018, 0.019, 0.021), 0.56),
            (self.thread, (0.286, 0.257, 0.216), 0.77),
            (self.chrome, (0.66, 0.71, 0.76), 0.17),
        ]:
            shader = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
            shader.inputs["Base Color"].default_value = (*color, 1)
            shader.inputs["Roughness"].default_value = rough

        # Edge distance of a cellular grain breaks up the reflected strip lights.
        for mat, pitch in [(self.leather, 780), (self.cover, 490)]:
            graph = mat.node_tree
            shader = next(n for n in graph.nodes if n.type == "BSDF_PRINCIPLED")
            coords = graph.nodes.new("ShaderNodeTexCoord")
            cells = graph.nodes.new("ShaderNodeTexVoronoi")
            cells.feature = "DISTANCE_TO_EDGE"
            cells.inputs["Scale"].default_value = pitch
            graph.links.new(coords.outputs["Object"], cells.inputs["Vector"])
            height = graph.nodes.new("ShaderNodeBump")
            height.inputs["Strength"].default_value = 0.46
            height.inputs["Distance"].default_value = 0.00039
            graph.links.new(cells.outputs["Distance"], height.inputs["Height"])
            existing = shader.inputs["Normal"].links
            if existing:
                graph.links.new(existing[0].from_socket, height.inputs["Normal"])
            graph.links.new(height.outputs["Normal"], shader.inputs["Normal"])
            shader.inputs["Specular IOR Level"].default_value = 0.31

    def point(self, x, height, depth):
        return self.hub + Vector((x, 0, 0)) + self.up * height + self.axis * depth

    def surface(self, name, rings, mat, loop=False):
        return self.cabin.surface("Wheel" + name, rings, mat, self.hub, loop)

    def skin(self, a, b, bias=0):
        """Asymmetric grip, raised palm pads and finger scallops on the back."""
        from math import exp

        relief = exp(-(((sin(a) - 0.39) / 0.239) ** 2))
        notch = max(0, -sin(b)) ** 5 * (0.00105 * cos(a * 32))
        seam = exp(-(((b - 2.53) / 0.062) ** 2))
        furrow = 0.00095 * seam
        radial = 0.017 + relief * 0.0042 + notch + bias - furrow
        axial = 0.0183 + relief * 0.002 + notch + bias - furrow
        radius = 0.173 - relief * 0.003 + radial * cos(b)
        return self.point(radius * cos(a), radius * sin(a), axial * sin(b))

    def interrupted_stitch(self, angle):
        return abs(sin(angle) - 0.078) < 0.174 or (sin(angle) < 0 and abs(abs(cos(angle)) - 0.42) < 0.145)

    def grip(self):
        angles = sorted([tau * i / 48 for i in range(48)] + [2.41, 2.486, 2.53, 2.58])
        self.surface(
            "Grip", [[self.skin(i * tau / 192, b) for b in angles] for i in range(192)], self.leather, True
        )
        # One indexed mesh for both crossed threads, rather than hundreds of objects.
        points, faces = [], []
        count = 156
        for i in range(count):
            angle = tau * i / count
            if self.interrupted_stitch(angle):
                continue
            for sign in (-1, 1):
                start = len(points)
                for j in range(6):
                    t = j / 5
                    a = angle + (t - 0.5) * tau / count
                    b = 2.53 + sign * (t - 0.5) * 0.51
                    over = 0.00025 if sign > 0 else -0.00018
                    lift = -0.00048 + (0.0014 + over) * sin(pi * t) ** 0.54
                    center = self.skin(a, b, lift)
                    tangent = (self.skin(a + 0.0001, b + sign * 0.00126) - self.skin(a, b)).normalized()
                    normal = (self.skin(a, b, 0.001) - self.skin(a, b)).normalized()
                    cross = tangent.cross(normal).normalized()
                    for k in range(5):
                        phase = tau * k / 5
                        points.append(center + 0.00039 * (cos(phase) * normal + sin(phase) * cross))
                        if j:
                            p = start + (j - 1) * 5
                            n = (k + 1) % 5
                            faces.append((p + k, p + n, p + n + 5, p + k + 5))
                faces.extend([tuple(range(start, start + 5)), tuple(range(start + 25, start + 30))])
        thread = geometry("Cabin_WheelCrossStitch", points, faces, self.thread)
        self.cabin.parts.append(_pivot(thread, self.hub))
        for a in [0.49, pi - 0.49, pi + 0.42, tau - 0.42]:
            self.surface(
                "LeatherJoin",
                [
                    [self.skin(a + da, k * tau / 36, lift) for k in range(36)]
                    for da, lift in [
                        (-0.009, -0.00075),
                        (-0.003, 0.00028),
                        (0.003, 0.00028),
                        (0.009, -0.00075),
                    ]
                ],
                self.cabin.black,
                True,
            )

    def shoulders(self, side):
        # The shoulder flares into the rim at the palm and pinches below the thumb.
        rows = []
        for x, z, d, h, w in [
            (0.048, 0.004, -0.008, 0.03, 0.021),
            (0.069, 0.008, -0.009, 0.034, 0.027),
            (0.094, 0.012, -0.008, 0.031, 0.023),
            (0.117, 0.012, -0.005, 0.027, 0.02),
            (0.137, 0.012, -0.004, 0.026, 0.018),
            (0.148, 0.013, -0.003, 0.029, 0.017),
            (0.154, 0.014, -0.002, 0.036, 0.016),
            (0.16, 0.015, 0, 0.042, 0.013),
            (0.166, 0.014, 0, 0.042, 0.011),
            (0.168, 0.014, 0, 0.038, 0.004),
        ]:
            rows.append(
                [
                    self.point(
                        side * x, z + h * _rounded(cos(i * pi / 16)), d + w * _rounded(sin(i * pi / 16))
                    )
                    for i in range(32)
                ]
            )
        self.surface("Shoulder", rows, self.leather)
        rows = []
        for z, x, w, d in [
            (-0.013, 0.044, 0.032, 0.029),
            (-0.044, 0.049, 0.03, 0.024),
            (-0.068, 0.055, 0.022, 0.021),
            (-0.095, 0.061, 0.018, 0.018),
            (-0.122, 0.064, 0.017, 0.016),
            (-0.139, 0.067, 0.021, 0.015),
            (-0.15, 0.068, 0.024, 0.013),
            (-0.157, 0.068, 0.023, 0.009),
        ]:
            row = []
            for i in range(32):
                u = _rounded(cos(i * pi / 16))
                row.append(
                    self.point(side * (x + w * u), z + u * w * 0.41, d * _rounded(sin(i * pi / 16)) - 0.003)
                )
            rows.append(row)
        self.surface("LowerSpoke", rows, self.leather)
        # Moulded horn symbol on each shoulder.
        for points in [
            [(103, 13), (106, 13), (111, 16), (111, 7), (106, 10), (103, 10), (103, 13)],
            [(113, 9), (114, 11.5), (113, 14)],
            [(115, 8), (116.4, 11.5), (115, 15)],
        ]:
            self.cabin.tube(
                "WheelHorn",
                [self.point(side * x * 0.001, z * 0.001, 0.0154 - (x - 103) * 0.00005) for x, z in points],
                0.00051,
                self.cabin.dash,
                self.hub,
            )

    def pillow(self):
        def row(depth, w, h):
            points = []
            for j in range(64):
                x = _rounded(cos(j * pi / 32), 0.58)
                z = _rounded(sin(j * pi / 32), 0.54)
                points.append(self.point(w * x * (1 + 0.09 * z), h * z - 0.002, depth))
            return points

        self.surface(
            "Carrier",
            [
                row(*r)
                for r in [
                    (-0.069, 0.048, 0.042),
                    (-0.055, 0.084, 0.057),
                    (-0.029, 0.099, 0.071),
                    (0.006, 0.1, 0.071),
                    (0.014, 0.099, 0.07),
                    (0.017, 0.097, 0.068),
                ]
            ],
            self.cabin.black,
        )
        self.surface(
            "Airbag",
            [
                row(*r)
                for r in [
                    (0.014, 0.094, 0.066),
                    (0.018, 0.096, 0.067),
                    (0.025, 0.096, 0.067),
                    (0.029, 0.095, 0.066),
                    (0.039, 0.091, 0.063),
                    (0.047, 0.086, 0.061),
                    (0.053, 0.079, 0.057),
                    (0.056, 0.067, 0.053),
                    (0.058, 0.058, 0.046),
                    (0.059, 0.045, 0.039),
                    (0.06, 0.029, 0.028),
                    (0.06, 0.013, 0.012),
                ]
            ],
            self.cover,
        )
        self.surface(
            "EdgeReveal",
            [
                row(*r)
                for r in [
                    (0.016, 0.095, 0.066),
                    (0.018, 0.0965, 0.0676),
                    (0.020, 0.0965, 0.0676),
                    (0.021, 0.095, 0.066),
                ]
            ],
            self.cabin.black,
            True,
        )
        self.airbag_legend()

    def airbag_legend(self):
        # All lettering remains independent geometry even when exported without fonts.
        font = bpy.data.curves.new("WheelMark", "FONT")
        font.body = "AIRBAG"
        font.size = 0.0066
        font.space_character = 1.28
        font.align_x = "CENTER"
        font.align_y = "CENTER"
        font.extrude = 0.00027
        font.bevel_depth = 0.00008
        text = bpy.data.objects.new("WheelMark", font)
        bpy.context.collection.objects.link(text)
        evaluated = text.evaluated_get(bpy.context.evaluated_depsgraph_get())
        mesh = bpy.data.meshes.new_from_object(evaluated)
        bpy.data.objects.remove(text, do_unlink=True)
        bpy.data.curves.remove(font)
        for v in mesh.vertices:
            x, y, z = v.co
            v.co = self.point(-x, y - 0.041, 0.0588 + y * 0.17 + z) - self.hub
        mark = bpy.data.objects.new("Cabin_WheelAirbagLegend", mesh)
        mark.location = self.hub
        mesh.materials.append(self.cabin.black)
        bpy.context.collection.objects.link(mark)
        self.cabin.parts.append(mark)

    def emblem(self):
        import roundels

        def point(x, z, h):
            return self.point(x, z + 0.004, h + 0.064) - self.hub

        for obj in roundels.make("Cabin_WheelBadge", point, 0.054, self.cabin.black, self.chrome):
            obj.location = self.hub
            self.cabin.parts.append(obj)

    def build(self):
        self.grip()
        for side in (-1, 1):
            self.shoulders(side)
        self.pillow()
        self.emblem()
