"""Golf IV interior trim for five- and three-door shells.

Metres, +X left, +Y aft. Panel coordinates are (inward projection, length
fraction, height). Each card and its fittings share one front-edge datum.
The proportions are reconstructed from the supplied cabin photograph.
"""

from math import cos, sin, tau, copysign, hypot

from mathutils import Matrix, Vector

import door_hardware
from sculpt import smooth
from finishes import grain
from wheels import geometry


def rounded(value, power=0.4):
    return copysign(abs(value) ** power, value)


def oval(n=32, power=0.4):
    return [(rounded(cos(i * tau / n), power), rounded(sin(i * tau / n), power)) for i in range(n)]


class Surfaces:
    def __init__(self, material):
        def textured(name, rgb, rough, pitch, strength):
            mat = material("Cabin_Door" + name, rgb, 0, rough)
            shader = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
            grain(mat, pitch, strength, 0.00032, shader.inputs["Normal"])
            return mat

        self.skin = textured("PVC", (0.026, 0.027, 0.029), 0.55, 645, 0.29)
        self.vinyl = textured("ArmPad", (0.016, 0.017, 0.019), 0.46, 810, 0.23)
        self.textile = textured("Cloth", (0.034, 0.036, 0.041), 0.81, 930, 0.56)
        cloth = next(n for n in self.textile.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
        cloth.inputs["Sheen Weight"].default_value = 0.21
        cloth.inputs["Sheen Tint"].default_value = (0.24, 0.24, 0.25, 1)
        self.satin = material("Cabin_DoorSwitch", (0.012, 0.013, 0.015), 0.02, 0.38)
        self.recess = material("Cabin_DoorWell", (0.0028, 0.0031, 0.0036), 0, 0.66)
        self.silver = material("Cabin_DoorChrome", (0.69, 0.713, 0.74), 0.94, 0.16)
        self.mark = material("Cabin_DoorLegend", (0.63, 0.645, 0.65), 0.02, 0.42)
        self.red = material("Cabin_DoorMarker", (0.37, 0.007, 0.003), 0.07, 0.23)
        self.wood = material("Cabin_DoorWood", (0.18, 0.036, 0.019), 0.04, 0.26)
        nt = self.wood.node_tree
        p = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
        p.inputs["Coat Weight"].default_value = 0.94
        p.inputs["Coat Roughness"].default_value = 0.115
        coord = nt.nodes.new("ShaderNodeTexCoord")
        stretch = nt.nodes.new("ShaderNodeVectorMath")
        stretch.operation = "MULTIPLY"
        stretch.inputs[1].default_value = (4.1, 1.3, 3.8)
        knots = nt.nodes.new("ShaderNodeTexNoise")
        knots.inputs["Scale"].default_value = 19
        knots.inputs["Detail"].default_value = 4
        knots.inputs["Distortion"].default_value = 1.65
        color = nt.nodes.new("ShaderNodeValToRGB")
        ramp = color.color_ramp
        ramp.elements[0].position, ramp.elements[0].color = 0.19, (0.042, 0.006, 0.003, 1)
        ramp.elements[1].position, ramp.elements[1].color = 0.82, (0.184, 0.037, 0.014, 1)
        ramp.elements.new(0.42).color = (0.094, 0.016, 0.005, 1)
        ramp.elements.new(0.48).color = (0.052, 0.007, 0.003, 1)
        nt.links.new(coord.outputs["Object"], stretch.inputs[0])
        nt.links.new(stretch.outputs[0], knots.inputs["Vector"])
        nt.links.new(knots.outputs["Fac"], color.inputs[0])
        nt.links.new(color.outputs[0], p.inputs["Base Color"])


class Card:
    def __init__(self, side, rear, mats, three=False):
        self.parts = []
        self.s = side
        self.three = three
        self.rear = rear
        self.driver = side == 1 and not rear
        self.tag = "Cabin_Door" + ("Left" if side == 1 else "Right") + ("Rear" if rear else "Front")
        if three:
            self.tag = "Three_Card" + ("Rear" if rear else "Front") + ("_L_" if side > 0 else "_R_")
        self.m = mats
        # Reserve the B-pillar width in the rear card datum. Keeping the rest
        # of its local coordinate frame linear avoids pinching the release.
        self.base = (0.526 if three else 0.424) if rear else -0.653
        self.length = 1.09 - self.base if rear else 0.985
        self.latch_pos = (0.255, 0.810) if rear else (0.49, 0.801)
        self.pull_root = 0.285 if rear else 0.49

    def local(self, d, u, h):
        # The rocker falls 16 mm toward the front axle. Follow its rise,
        # then tuck both ends behind the door pressing and clear the wheel arch.
        lift = 0.104 if self.rear else 0.084 + 0.016 * u
        z = h + lift * smooth(0.535, 0.268, h)
        y = u * self.length
        if not self.rear:
            # Wrap the forward return around the foot of the A-pillar.
            y += 0.079 * smooth(0.453, 0.345, z) * smooth(0.17, 0, u)
            tail = smooth(0.66, 1, u)
            y += tail * ((0.146 if self.three else 0) - 0.063 - 0.057 * smooth(0.570, 0.341, z))
            # Retract the trim around the ends of the dashboard.
            d -= 0.031 * smooth(0.349, 0.267, u) * smooth(0.435, 0.488, z) * smooth(0.902, 0.845, z)
        return Vector((-self.s * d, y, z - 0.52))

    def mesh(self, name, verts, faces, mat, smooth=True):
        # These rigid components are mounted on the contoured skin. Transform
        # their centres with the card, preserving the original section radii.
        if name.startswith(("Woofer", "Grille", "Marker", "LockPin", "LockCollar")):
            u = sum(v[1] for v in verts) / len(verts)
            z = sum(v[2] for v in verts) / len(verts)
            c = self.local(0, u, z)
            points = [c + Vector((-self.s * d, (t - u) * self.length, h - z)) for d, t, h in verts]
        else:
            points = [self.local(*v) for v in verts]
        obj = geometry(self.tag + name, points, faces, mat, smooth)
        obj.location = (self.s * 0.72, self.base, 0.52)
        self.parts.append(obj)
        return obj

    def pivot(self, d, u, z, child_count=0):
        """Locate the last moving part on its hinge and bind its markings."""
        obj = self.parts[-1 - child_count]
        delta = self.local(d, u, z)
        obj.data.transform(Matrix.Translation(-delta))
        obj.location += delta
        for child in self.parts[len(self.parts) - child_count :]:
            child.parent = obj
            child.location = -delta

    def loft(self, name, rows, mat, loop=False):
        n = len(rows[0])
        points = [p for row in rows for p in row]
        faces = []
        for i in range(len(rows) if loop else len(rows) - 1):
            a, b = n * i, n * ((i + 1) % len(rows))
            for j in range(n):
                k = (j + 1) % n
                faces.append((a + j, a + k, b + k, b + j))
        if not loop:
            faces += [tuple(range(n)), tuple(range(len(points) - n, len(points)))]
        obj = self.mesh(name, points, faces, mat)
        if not loop:
            for p in obj.data.polygons[-2:]:
                p.use_smooth = False

    def rail(self, name, profile, mat, power=0.62, count=16, subdivisions=1):
        if subdivisions > 1:
            stations = [(u, d, z, w, h) for d, u, z, w, h in profile]
            profile = [(d, u, z, w, h) for u, d, z, w, h in door_hardware.fair(stations, subdivisions)]
        # Elliptical sections normal to a curved line in the door plane.
        ring = oval(count, power)
        rows = []
        for i, (d, u, z, w, h) in enumerate(profile):
            a, b = profile[max(i - 1, 0)], profile[min(i + 1, len(profile) - 1)]
            y, v = (b[1] - a[1]) * self.length, b[2] - a[2]
            length = hypot(y, v)
            rows.append(
                [(d + w * x, u - v * h * t / (length * self.length), z + y * h * t / length) for x, t in ring]
            )
        self.loft(name, rows, mat)

    def face(self, name, u, z, width, height, profile, mat, power=0.38, slope=0):
        """Loft a bezel in the YZ plane. The local depth may reverse to recess a grip."""
        ring = oval(40, power)
        rows = [
            [
                (d, u + width * r * x / self.length, z + height * r * y + width * r * x * slope)
                for x, y in ring
            ]
            for d, r in profile
        ]
        self.loft(name, rows, mat)

    def shell(self):
        # Shoulder roll, deep upper shut line, recessed centre and lower skirt.
        profile = [
            (0.268, 0.026, 0.022),
            (0.272, 0.042, 0.011),
            (0.282, 0.049, 0.004),
            (0.309, 0.051, 0.003),
            (0.383, 0.049, 0.002),
            (0.458, 0.046, 0.001),
            (0.490, 0.049, 0.001),
            (0.504, 0.054, 0.001),
            (0.513, 0.056, 0.001),
            (0.520, 0.053, 0.001),
            (0.524, 0.046, 0.001),
            (0.531, 0.041, 0.001),
            (0.562, 0.037, 0.001),
            (0.646, 0.034, 0.001),
            (0.689, 0.038, 0.001),
            (0.709, 0.045, 0.001),
            (0.722, 0.051, 0.001),
            (0.728, 0.052, 0.001),
            (0.732, 0.048, 0.001),
            (0.734, 0.042, 0.001),
            (0.737, 0.042, 0.001),
            (0.741, 0.050, 0.001),
            (0.746, 0.054, 0.001),
            (0.757, 0.055, 0.001),
            (0.765, 0.051, 0.001),
            (0.774, 0.047, 0.001),
            (0.802, 0.042, 0.001),
            (0.821, 0.042, 0.001),
            (0.834, 0.042, 0.001),
            (0.847, 0.043, 0.001),
            (0.872, 0.038, 0.002),
            (0.885, 0.030, 0.004),
            (0.892, 0.016, 0.006),
            (0.894, 0.003, 0.012),
        ]
        rows = []
        for z, d, edge in profile:
            # Follow the rear arch and leave room behind the ends of the dashboard.
            limit = 1
            if self.rear:
                edge_y = 0.757 + 0.133 * smooth(0.252, 0.749, z) + 0.198 * smooth(0.619, 0.863, z)
                limit = min(1, (edge_y - self.base) / self.length)

            def point(u, depth):
                shoulder = max(0, (z - 0.54) / 0.354)
                crown = 0.006 * sin(u * 3.14159)
                rise = (0.012 + 0.021 * u if self.rear else 0.012 * u) * shoulder
                latch_u, latch_z = self.latch_pos
                cup = (
                    0
                    if self.three and self.rear
                    else smooth(0.098, 0.062, abs(u - latch_u) * self.length)
                    * smooth(0.050, 0.021, abs(z + rise - latch_z))
                )
                return depth + crown - 0.022 * cup, u, z + rise

            front, back = edge - 0.001, limit - edge + 0.001
            row = [
                point(front, -0.013),
                point(front, d - 0.021),
                point(front + 0.003, d - 0.009),
                point(front + 0.008, d - 0.003),
                point(front + 0.017, d),
            ]
            row += [point(front + 0.025 + (back - front - 0.05) * i / 40, d) for i in range(41)]
            row += [
                point(back - 0.017, d),
                point(back - 0.008, d - 0.003),
                point(back - 0.003, d - 0.009),
                point(back, d - 0.021),
                point(back, -0.013),
            ]
            rows.append(row)
        self.loft("Shell", rows, self.m.skin)
        self.rail(
            "Weatherstrip",
            [
                (0.004, u, 0.894 + (0.012 + 0.021 * u if self.rear else 0.012 * u), 0.008, 0.005)
                for u in [0.01, 0.03, 0.35, 0.72, 0.97, 0.99]
            ],
            self.m.recess,
        )
        # Broad fabric panel curves into a narrow forward return below the latch.
        begin, end = (0.035, (0.897 - self.base) / self.length) if self.rear else (0.281, 0.972)
        rows = []
        for i in range(51):
            t = (1 - cos(i * tau / 100)) * 0.5
            u = begin + (end - begin) * t
            turn = max(0, 1 - t / 0.17)
            tail = max(0, (t - 0.90) / 0.10)
            bottom = 0.513 + 0.056 * turn**2 + 0.023 * tail**2
            top = 0.717 - 0.080 * turn**2.5 - 0.021 * tail**2 + 0.012 * t
            projection = 0.053 + 0.008 * sin(t * 3.14159) - 0.012 * (turn**3 + tail**3)
            taper = 0.121 * t**3 / self.length if self.rear else 0
            rows.append(
                [
                    (projection + d, u - taper * (1 - f), bottom + (top - bottom) * f)
                    for f, d in [
                        (0, -0.021),
                        (0.005, -0.009),
                        (0.032, -0.004),
                        (0.080, 0),
                        (0.24, 0.002),
                        (0.58, 0.005),
                        (0.84, 0.003),
                        (0.92, 0.001),
                        (0.96, -0.001),
                        (0.987, -0.004),
                        (1, -0.011),
                        (0.995, -0.023),
                    ]
                ]
            )
        self.loft("Insert", rows, self.m.textile)
        self.rail(
            "InsertPiping",
            [(r[-3][0] + 0.001, r[-3][1], r[-3][2], 0.0018, 0.0016) for r in rows],
            self.m.vinyl,
            0.98,
            8,
        )

    def latch(self):
        door_hardware.latch(self, *self.latch_pos, oval(24, 0.48))
        pin = 0.895 if self.rear else 0.909
        h = 0.894 + (0.012 + 0.021 * pin if self.rear else 0.012 * pin)
        self.horizontal(
            "LockCollar",
            (0.019, pin, h),
            (0.008, 0.008),
            [(-0.011, 0.97), (0, 1.07), (0.0014, 0.98), (0.002, 0.78), (0.002, 0.57), (-0.012, 0.55)],
            self.m.recess,
            1,
            True,
        )
        self.loft(
            "LockPin",
            [
                [(0.019 + x * r, pin + y * r / self.length, h + v) for x, y in oval(16, 1)]
                for v, r in [
                    (-0.02, 0.0039),
                    (0.001, 0.0039),
                    (0.002, 0.004),
                    (0.024, 0.0038),
                    (0.027, 0.005),
                    (0.029, 0.004),
                ]
            ],
            self.m.satin,
        )

    def horizontal(self, name, center, extent, sections, mat, power=0.32, loop=False):
        d, u, z = center
        w, half_length = extent
        ring = oval(28, power)
        self.loft(
            name,
            [
                [(d + w * x * r, u + half_length * y * r / self.length, z + h) for x, y in ring]
                for h, r in sections
            ],
            mat,
            loop=loop,
        )

    def armrest(self):
        # Longitudinal section of the moulded support flares into the elbow pad.
        start, end = (0.115, (0.802 - self.base) / self.length) if self.rear else (0.315, 0.949)
        sections = []
        profile = [
            (0, 0.45, 0.12),
            (0.01, 0.68, 0.52),
            (0.032, 0.88, 0.90),
            (0.06, 0.98, 0.99),
            (0.12, 1, 1),
            (0.25, 1, 1),
            (0.329, 1, 1),
            (0.345, 1, 1),
            (0.36, 1, 1),
            (0.38, 1, 1),
            (0.48, 1, 1),
            (0.615, 1, 1),
            (0.646, 1, 1),
            (0.667, 1, 1),
            (0.683, 1, 1),
            (0.72, 0.98, 0.963),
            (0.78, 0.935, 0.926),
            (0.85, 0.95, 0.879),
            (0.91, 1.02, 0.78),
            (0.947, 1.02, 0.64),
            (0.978, 0.9, 0.44),
            (0.995, 0.7, 0.22),
            (1, 0.44, 0.07),
        ]
        for t, h, w in door_hardware.fair(profile, 2):
            u = start + (end - start) * t
            shift = 0.0
            if not self.driver and not (self.three and self.rear):
                # Sweep down under the diagonal pull, then rise into its heel.
                distance = (u - self.pull_root) * self.length
                recess = smooth(-0.035, 0.035, distance) * smooth(0.155, 0.082, distance)
                w -= 0.24 * recess
                shift -= 0.029 * recess
            shift += 0.013 * smooth(0.73, 0.995, t)
            depth = 0.046 * smooth(0.097, 0.077, abs(u - 0.621) * self.length) if self.driver else 0
            sections.append(
                [
                    (0.047 + w * d, u, 0.566 + (z - 0.566) * h + shift * smooth(0.514, 0.605, z))
                    for d, z in [
                        (-0.016, 0.516),
                        (0.012, 0.517),
                        (0.026, 0.522),
                        (0.034, 0.533),
                        (0.045, 0.543),
                        (0.058, 0.55),
                        (0.072, 0.554),
                        (0.082, 0.561),
                        (0.088, 0.571),
                        (0.091, 0.585),
                        (0.091, 0.601),
                        (0.090, 0.606),
                        (0.088, 0.61),
                        (0.081, 0.614),
                        (0.078, 0.614),
                        (0.076, 0.614 - depth),
                        (0.02, 0.614 - depth),
                        (0.017, 0.614),
                        (0.015, 0.609),
                        (-0.009, 0.584),
                    ]
                ]
            )
        self.loft("Armrest", sections, self.m.vinyl)
        self.rail(
            "PadWelt",
            [(row[6][0], row[6][1], row[6][2], 0.00145, 0.0011) for row in sections],
            self.m.satin,
            0.91,
            8,
        )
        if self.three and self.rear:
            return
        door_hardware.switches(self, oval(16, 0.40))
        if self.driver:
            # A deep finger recess below the top ledge, beside the walnut appliqué.
            self.horizontal(
                "GripRim",
                (0.095, 0.621, 0.614),
                (0.030, 0.092),
                [
                    (-0.007, 0.99),
                    (0.001, 1),
                    (0.003, 0.97),
                    (0.004, 0.91),
                    (0.004, 0.84),
                    (0.001, 0.81),
                    (-0.007, 0.82),
                ],
                self.m.satin,
                loop=True,
            )
            self.horizontal(
                "GripWell",
                (0.095, 0.621, 0.614),
                (0.0247, 0.076),
                [
                    (-0.042, 0.19),
                    (-0.042, 0.772),
                    (-0.04, 0.87),
                    (-0.037, 0.927),
                    (-0.004, 0.99),
                    (0.002, 1),
                    (0.002, 0.94),
                    (-0.003, 0.92),
                    (-0.035, 0.85),
                    (-0.038, 0.78),
                    (-0.038, 0.2),
                ],
                self.m.recess,
            )
            self.rail(
                "WoodRail",
                [
                    (0.048 + 0.091 * w, u, z, 0.004 * r, 0.013 * r)
                    for u, w, z, r in [
                        (0.347, 0.876, 0.59, 0.22),
                        (0.355, 0.927, 0.591, 0.70),
                        (0.369, 0.992, 0.592, 0.97),
                        (0.389, 1, 0.592, 1),
                        (0.497, 1, 0.592, 1),
                        (0.60, 1, 0.592, 1),
                        (0.725, 1.008, 0.593, 1),
                        (0.771, 0.982, 0.594, 0.91),
                        (0.782, 0.98, 0.594, 0.52),
                        (0.785, 0.977, 0.594, 0.24),
                    ]
                ],
                self.m.wood,
                0.39,
                subdivisions=3,
            )
        else:
            door_hardware.pull(self, oval(24, 0.58))

    def pocket(self):
        # Open double-walled bin. The two sides return into the panel at each end.
        start, end = (0.376, 0.967)
        cross = [
            (0.034, 0.30),
            (0.080, 0.30),
            (0.098, 0.307),
            (0.106, 0.322),
            (0.109, 0.362),
            (0.112, 0.421),
            (0.116, 0.442),
            (0.115, 0.448),
            (0.112, 0.451),
            (0.108, 0.451),
            (0.105, 0.447),
            (0.105, 0.438),
            (0.098, 0.358),
            (0.094, 0.329),
            (0.088, 0.321),
            (0.038, 0.32),
        ]
        rows = []
        profile = [
            (0, 0.01, -0.029),
            (0.008, 0.19, -0.014),
            (0.031, 0.54, -0.003),
            (0.061, 0.825, 0),
            (0.12, 0.996, 0),
            (0.21, 1, 0.001),
            (0.47, 0.98, 0.009),
            (0.75, 0.91, 0.023),
            (0.90, 0.84, 0.026),
            (0.955, 0.71, 0.024),
            (0.987, 0.38, 0.014),
            (1, 0.02, -0.008),
        ]
        for t, width, raise_z in door_hardware.fair(profile, 3):
            rows.append(
                [
                    (
                        0.040 + (d - 0.040) * width,
                        start + (end - start) * t,
                        z + raise_z * smooth(0.30, 0.444, z),
                    )
                    for d, z in cross
                ]
            )
        self.loft("MapPocket", rows, self.m.skin)
        self.rail(
            "PocketLip",
            [(row[8][0], row[8][1], row[8][2], 0.0035, 0.0029) for row in rows],
            self.m.vinyl,
            0.8,
            10,
        )
        self.rail(
            "FeltLiner",
            [
                (
                    0.050 + (row[3][0] - 0.050) * 0.39,
                    row[3][1],
                    row[14][2],
                    max(0.001, (row[14][0] - 0.05) * 0.44),
                    0.0014,
                )
                for row in rows
            ],
            self.m.recess,
            0.48,
        )
        u = 0.888
        self.face(
            "MarkerFrame",
            u,
            0.363,
            0.035,
            0.014,
            [(0.081, 1), (0.1, 1), (0.104, 0.953), (0.105, 0.85)],
            self.m.satin,
        )
        self.face(
            "Marker",
            u,
            0.363,
            0.031,
            0.011,
            [(0.103, 1), (0.106, 0.97), (0.107, 0.89), (0.1075, 0.3)],
            self.m.red,
        )

    def woofer(self):
        u, z = (0.189, 0.403) if self.rear else (0.298, 0.401)
        r = 0.067 if self.rear else 0.074
        self.face(
            "WooferSurround",
            u,
            z,
            r,
            r,
            [
                (0.033, 1),
                (0.056, 1),
                (0.067, 0.975),
                (0.072, 0.939),
                (0.072, 0.89),
                (0.069, 0.875),
                (0.063, 0.87),
            ],
            self.m.skin,
            1,
        )
        self.face(
            "Woofer",
            u,
            z,
            r,
            r,
            [(0.060, 0.881), (0.066, 0.88), (0.067, 0.84), (0.067, 0.20)],
            self.m.recess,
            1,
        )
        # A continuous domed honeycomb, with shared vertices and through-holes.
        # All cells form one mesh. A separate acoustic backing shadows each bore.
        points, faces, shared = [], [], {}
        pitch = 0.071

        def vertex(x, y):
            key = round(x, 5), round(y, 5)
            if key not in shared:
                shared[key] = len(points)
                d = 0.076 - 0.008 * (x * x + y * y)
                points.append((d, u + x * r / self.length, z + y * r))
            return shared[key]

        for j in range(-14, 15):
            for i in range(-12, 13):
                x, y = pitch * (i + (j % 2) * 0.5), pitch * j * 0.8660254
                if hypot(x, y) > 0.885:
                    continue
                rings = []
                for radius in (1, 0.68):
                    a = radius * pitch / (3**0.5)
                    rings.append(
                        [
                            vertex(x + a * cos(tau * (k + 0.5) / 6), y + a * sin(tau * (k + 0.5) / 6))
                            for k in range(6)
                        ]
                    )
                outer, inner = rings
                for k in range(6):
                    faces.append((outer[k - 1], outer[k], inner[k], inner[k - 1])[:: -self.s])
        grille = self.mesh("Grille", points, faces, self.m.skin)
        if grille.data.polygons[0].normal.x * self.s > 0:
            grille.data.flip_normals()

    def build(self):
        self.shell()
        if not (self.three and self.rear):
            self.latch()
        self.armrest()
        if not self.rear:
            self.pocket()
        self.woofer()
        return self.parts


def build(material, box):
    surfaces = Surfaces(material)
    parts = []
    for side in (1, -1):
        for rear in (False, True):
            standard = Card(side, rear, surfaces)
            long = Card(side, rear, surfaces, three=True)
            parts.extend(standard.build())
            parts.extend(long.build())
            # Reuse the same datablocks for the unchanged front-end hardware.
            if not rear:
                originals = {o.name[len(standard.tag) :]: o for o in standard.parts}
                for o in long.parts:
                    tag = o.name[len(long.tag) :]
                    if long.driver and tag.startswith(("Rocker", "Switch", "LockButton", "UnlockButton")):
                        continue
                    if tag.startswith(
                        (
                            "Rocker",
                            "Selector",
                            "Mirror",
                            "Switch",
                            "LockButton",
                            "UnlockButton",
                            "LockLamp",
                            "WindowLock",
                            "Woofer",
                            "Grille",
                            "Release",
                            "FingerCup",
                            "Escutcheon",
                            "Pivot",
                        )
                    ):
                        o.data = originals[tag].data
    return parts
