"""Interchangeable three-spoke steering wheels for the Golf 1J study.

The four-spoke assembly remains in cabin.build. Sport is a custom design rather
than a factory part reference. All three share the same mounting point and axis.
"""

from math import cos, exp, pi, sin, tau

import bpy
from mathutils import Vector

from cabin import _Cabin, _SteeringWheel, _rounded


class _ThreeSpoke(_SteeringWheel):
    def __init__(self, cabin, sport):
        super().__init__(cabin, Vector((0.343, -0.193, 0.767)))
        self.sport = sport
        self.trim = self.chrome.copy()
        self.trim.name = "Cabin_WheelBrushed"
        self._surface_color(self.trim, (0.34, 0.35, 0.37), 0.31)
        self._surface_color(self.thread, (0.53, 0.012, 0.008) if sport else (0.09, 0.084, 0.081), 0.71)
        if sport:
            self._surface_color(self.cover, (0.012, 0.013, 0.014), 0.45)

    @staticmethod
    def _surface_color(mat, rgb, rough):
        shader = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
        shader.inputs["Base Color"].default_value = (*rgb, 1)
        shader.inputs["Roughness"].default_value = rough

    def interrupted_stitch(self, angle):
        # The lower branch terminates at six o'clock on the three-spoke wheels.
        return (
            abs(sin(angle) - 0.078) < 0.20
            or (sin(angle) < 0 and abs(cos(angle)) < 0.262)
            or (self.sport and sin(angle) > 0 and abs(cos(angle)) < 0.043)
        )

    def skin(self, a, b, bias=0):
        if not self.sport:
            return super().skin(a, b, bias)
        # Thicker palms, deeper thumb rests and a softened flat at the knees.
        bulge = exp(-(((sin(a) - 0.388) / 0.146) ** 2))
        notch = max(0, -sin(b)) ** 5 * (0.0011 * cos(a * 32))
        seam = 0.0011 * exp(-(((b - 2.53) / 0.062) ** 2))
        thickness = 0.0195 + bias + notch - seam
        radius = 0.167 - 0.007 * bulge + (thickness + 0.006 * bulge) * cos(b)
        x = radius * cos(a)
        z = radius * sin(a)
        if z < 0:
            z += 0.014 * exp(-((x / 0.069) ** 2))
        return self.point(x, z, (thickness + 0.0019 + 0.003 * bulge) * sin(b))

    def grip(self):
        super().grip()
        if self.sport:
            self.surface(
                "CentreBand",
                [
                    [self.skin(pi / 2 + delta, i * tau / 56, lift) for i in range(56)]
                    for delta, lift in [
                        (-0.039, -0.001),
                        (-0.036, 0.0005),
                        (-0.031, 0.0009),
                        (0.031, 0.0009),
                        (0.036, 0.0005),
                        (0.039, -0.001),
                    ]
                ],
                self.cabin.release,
                True,
            )

    def shoulders(self, side):
        rows = []
        # Shoulder webs blend into the palm with a chamfered lip on the horn pad.
        slices = [
            (0.035, 0.008, -0.019, 0.043, 0.023),
            (0.057, 0.011, -0.01, 0.04, 0.027),
            (0.076, 0.009, -0.007, 0.034, 0.023),
            (0.094, 0.007, -0.004, 0.029, 0.021),
            (0.116, 0.007, -0.002, 0.025, 0.018),
            (0.133, 0.008, -0.001, 0.025, 0.017),
            (0.145, 0.01, 0, 0.027, 0.016),
            (0.154, 0.011, 0, 0.035, 0.015),
            (0.159, 0.013, 0, 0.039, 0.013),
            (0.165, 0.014, 0, 0.032, 0.009),
        ]
        for x, z, d, h, w in slices:
            rows.append(
                [
                    self.point(
                        side * x, z + h * _rounded(cos(i * pi / 16)), d + w * _rounded(sin(i * pi / 16))
                    )
                    for i in range(32)
                ]
            )
        self.surface("Bridge", rows, self.leather)
        if self.sport:
            self.surface(
                "Inlay",
                [
                    [
                        self.point(
                            side * x,
                            0.01 + h * _rounded(cos(i * pi / 16)),
                            depth + 0.0022 * _rounded(sin(i * pi / 16)),
                        )
                        for i in range(32)
                    ]
                    for x, h, depth in [
                        (0.075, 0.019, 0.016),
                        (0.084, 0.019, 0.017),
                        (0.105, 0.014, 0.0175),
                        (0.124, 0.011, 0.0175),
                        (0.135, 0.009, 0.017),
                        (0.138, 0.006, 0.015),
                    ]
                ],
                self.trim,
            )
        front = 0.020 if self.sport else 0.0171
        for line in [
            [(101, 11), (104, 11), (109, 14), (109, 5), (104, 8), (101, 8), (101, 11)],
            [(111, 7), (112, 9.5), (111, 12)],
            [(113, 6), (114.4, 9.5), (113, 13)],
        ]:
            self.cabin.tube(
                "WheelHorn",
                [self.point(side * x * 0.001, z * 0.001, front) for x, z in line],
                0.00056,
                self.cabin.black,
                self.hub,
            )

    def lower(self):
        def section(half_width, height, depth, offset):
            return [
                self.point(
                    half_width * _rounded(cos(i * pi / 16), 0.69),
                    height,
                    offset + depth * _rounded(sin(i * pi / 16), 0.69),
                )
                for i in range(32)
            ]

        shift = 0.017 if self.sport else 0
        self.surface(
            "Keel",
            [
                section(w, z + shift * t, d, offset)
                for w, z, d, offset, t in [
                    (0.072, -0.018, 0.027, -0.004, 0),
                    (0.064, -0.048, 0.025, -0.002, 0),
                    (0.049, -0.068, 0.022, 0, 0),
                    (0.038, -0.084, 0.019, 0, 0.05),
                    (0.033, -0.107, 0.018, 0, 0.21),
                    (0.033, -0.125, 0.017, 0, 0.49),
                    (0.037, -0.143, 0.016, 0, 0.75),
                    (0.043, -0.153, 0.014, 0, 0.86),
                    (0.047, -0.159, 0.013, 0, 0.94),
                    (0.046, -0.165, 0.009, 0, 1),
                ]
            ],
            self.leather,
        )
        if self.sport:
            self.surface(
                "KeelInsert",
                [
                    section(w, z, d, offset)
                    for w, z, d, offset in [
                        (0.035, -0.068, 0.003, 0.018),
                        (0.032, -0.078, 0.003, 0.02),
                        (0.023, -0.098, 0.004, 0.018),
                        (0.022, -0.119, 0.003, 0.017),
                        (0.025, -0.134, 0.003, 0.015),
                        (0.023, -0.138, 0.002, 0.013),
                    ]
                ],
                self.trim,
            )
            self.surface(
                "KeelRecess",
                [
                    section(w, z, 0.0018, offset)
                    for w, z, offset in [
                        (0.011, -0.09, 0.022),
                        (0.012, -0.093, 0.022),
                        (0.011, -0.111, 0.021),
                        (0.01, -0.12, 0.02),
                        (0.008, -0.122, 0.02),
                    ]
                ],
                self.cabin.black,
            )
            for i, mat in enumerate((self.cabin.release, self.chrome, self.cabin.black)):
                x = (i - 1) * 0.005
                self.cabin.tube(
                    "WheelPlaque",
                    [self.point(x - 0.0016, -0.109, 0.0232), self.point(x + 0.0016, -0.102, 0.0232)],
                    0.0014,
                    mat,
                    self.hub,
                )

    def pillow(self):
        # A rounded triangular horn pad and a separate perimeter reveal.
        def section(depth, scale):
            row = []
            for j in range(64):
                t = j * tau / 64
                c, s = cos(t), sin(t)
                z = 0.071 * _rounded(s, 0.84) - 0.005
                w = 0.084 if not self.sport else 0.076
                x = w * _rounded(c, 0.92) * (1 + 0.31 * s)
                row.append(self.point(scale * x, scale * z, depth))
            return row

        self.surface(
            "Carrier",
            [
                section(d, r)
                for d, r in [
                    (-0.079, 0.64),
                    (-0.057, 0.94),
                    (-0.038, 1.04),
                    (-0.014, 1.065),
                    (0.011, 1.066),
                    (0.018, 1.03),
                ]
            ],
            self.cabin.black,
        )
        self.surface(
            "Reveal",
            [section(d, r) for d, r in [(0.012, 1.02), (0.014, 1.041), (0.017, 1.042), (0.019, 1.02)]],
            self.cabin.black,
            True,
        )
        self.surface(
            "Airbag",
            [
                section(d, r)
                for d, r in [
                    (0.014, 1.008),
                    (0.023, 1.014),
                    (0.033, 0.998),
                    (0.043, 0.956),
                    (0.05, 0.889),
                    (0.055, 0.784),
                    (0.058, 0.667),
                    (0.059, 0.57),
                    (0.06, 0.398),
                    (0.06, 0.156),
                ]
            ],
            self.cover,
        )
        self.airbag_legend()

    def build(self):
        self.lower()
        super().build()


class _GTI(_ThreeSpoke):
    """Single-piece moulding traced in the steering plane from the reference."""

    def __init__(self, cabin):
        super().__init__(cabin, False)
        self._surface_color(self.thread, (0.009, 0.009, 0.010), 0.74)
        self._surface_color(self.leather, (0.009, 0.009, 0.010), 0.30)
        self._surface_color(self.cover, (0.013, 0.013, 0.015), 0.58)

    def skin(self, a, b, bias=0):
        # Contoured thumb rests, finger grips on the back and a shallow stitch channel.
        thumb = exp(-(((sin(a) - 0.335) / 0.146) ** 2))
        ridge = max(0, -sin(b)) ** 5 * (0.0007 * cos(32 * a))
        groove = 0.0006 * exp(-(((b - 2.53) / 0.068) ** 2))
        thickness = 0.0152 + bias + ridge - groove
        radius = 0.173 - 0.0022 * thumb + (thickness + 0.0026 * thumb) * cos(b)
        return self.point(radius * cos(a), radius * sin(a), (thickness + 0.0018 + 0.002 * thumb) * sin(b))

    def grip(self):
        super().grip()
        # Dark thread sits inside the rolled edge. Sink only this variant's stitch.
        thread = next(o for o in reversed(self.cabin.parts) if o.name.startswith("Cabin_WheelCrossStitch"))
        for v in thread.data.vertices:
            v.co -= self.axis * 0.00035
        for angle in [pi * 1.38, pi * 1.62]:
            self.surface(
                "Cuff",
                [
                    [self.skin(angle + delta, i * tau / 44, lift) for i in range(44)]
                    for delta, lift in [
                        (-0.011, -0.0006),
                        (-0.007, 0.0008),
                        (0.007, 0.0008),
                        (0.011, -0.0006),
                    ]
                ],
                self.cabin.black,
                True,
            )

    def shoulders(self, side):
        # The grip wraps over both tips of the one-piece horn pad.
        self.surface(
            "Shoulder",
            [
                [
                    self.point(side * x, h * _rounded(cos(i * pi / 16)), d * _rounded(sin(i * pi / 16)))
                    for i in range(32)
                ]
                for x, h, d in [
                    (0.129, 0.017, 0.007),
                    (0.139, 0.021, 0.012),
                    (0.148, 0.025, 0.016),
                    (0.155, 0.029, 0.017),
                    (0.161, 0.035, 0.014),
                    (0.17, 0.042, 0.009),
                ]
            ],
            self.leather,
        )
        self.surface(
            "ShoulderGap",
            [
                [
                    self.point(
                        side * x, 0.026 * _rounded(cos(i * pi / 16)), 0.016 * _rounded(sin(i * pi / 16))
                    )
                    for i in range(32)
                ]
                for x in [0.142, 0.144]
            ],
            self.cabin.black,
        )

    def lower(self):
        self.surface(
            "Keel",
            [
                [
                    self.point(w * _rounded(cos(i * pi / 16)), z, d * _rounded(sin(i * pi / 16)))
                    for i in range(32)
                ]
                for z, w, d in [
                    (-0.096, 0.028, 0.021),
                    (-0.124, 0.029, 0.022),
                    (-0.137, 0.029, 0.019),
                    (-0.146, 0.031, 0.018),
                    (-0.157, 0.041, 0.016),
                    (-0.163, 0.057, 0.011),
                    (-0.166, 0.061, 0.006),
                ]
            ],
            self.leather,
        )

    @staticmethod
    def bulge(x, z):
        # Two smooth blends, from the medallion to the palms and to the lower web.
        r = (x * x + z * z) ** 0.5
        grip = exp(-((x / 0.103) ** 2 + (z / 0.125) ** 2))
        return 0.011 + 0.043 * grip + 0.009 * exp(-((r / 0.067) ** 2))

    def pillow(self):
        sections = [
            (-0.13, 0.027),
            (-0.129, 0.029),
            (-0.125, 0.03),
            (-0.118, 0.03),
            (-0.11, 0.031),
            (-0.103, 0.033),
            (-0.098, 0.036),
            (-0.091, 0.043),
            (-0.083, 0.052),
            (-0.075, 0.061),
            (-0.066, 0.069),
            (-0.054, 0.078),
            (-0.045, 0.086),
            (-0.039, 0.093),
            (-0.034, 0.102),
            (-0.030, 0.115),
            (-0.028, 0.125),
            (-0.026, 0.136),
            (-0.024, 0.142),
            (-0.021, 0.146),
            (-0.014, 0.147),
            (-0.007, 0.148),
            (0, 0.148),
            (0.01, 0.147),
            (0.018, 0.146),
            (0.023, 0.143),
            (0.025, 0.137),
            (0.026, 0.126),
            (0.028, 0.116),
            (0.032, 0.105),
            (0.037, 0.094),
            (0.043, 0.081),
            (0.05, 0.068),
            (0.056, 0.057),
            (0.062, 0.045),
            (0.066, 0.034),
            (0.069, 0.022),
            (0.071, 0.011),
            (0.0715, 0.003),
        ]
        rows = []
        for z, w in sections:
            row = []
            for j in range(96):
                a = j * tau / 96
                u = sin(a)
                x = w * u
                d = (
                    self.bulge(x, z)
                    if cos(a) >= 0
                    else 0.015 + 0.031 * exp(-((x / 0.089) ** 2 + (z / 0.095) ** 2))
                )
                edge = max(0, 1 - abs(u) ** 8) ** 0.37
                depth = d * edge * (1 if cos(a) >= 0 else -1)
                if z > 0.055:
                    depth *= max(0.1, 1 - ((z - 0.055) / 0.017) ** 2) ** 0.47
                row.append(self.point(x, z, depth))
            rows.append(row)
        self.surface("Airbag", rows, self.cover)
        self.surface(
            "Carrier",
            [
                [
                    self.point(w * _rounded(cos(i * tau / 64)), h * _rounded(sin(i * tau / 64)), d)
                    for i in range(64)
                ]
                for d, w, h in [
                    (-0.076, 0.042, 0.039),
                    (-0.063, 0.068, 0.053),
                    (-0.036, 0.08, 0.056),
                    (-0.016, 0.071, 0.044),
                ]
            ],
            self.cabin.black,
        )
        # Recessed circular bezel and a subtly crowned centre.
        for name, mat, profile in [
            (
                "PadSeam",
                self.cabin.black,
                [
                    (0.051, 0.045),
                    (0.056, 0.047),
                    (0.057, 0.05),
                    (0.0566, 0.052),
                    (0.055, 0.053),
                    (0.053, 0.052),
                ],
            ),
            (
                "PadFace",
                self.cover,
                [
                    (0.0001, 0.05),
                    (0.05, 0.05),
                    (0.0549, 0.052),
                    (0.0545, 0.0535),
                    (0.051, 0.0554),
                    (0.047, 0.0565),
                    (0.041, 0.058),
                    (0.03, 0.06),
                    (0.0001, 0.061),
                ],
            ),
            (
                "BadgeSeat",
                self.cabin.black,
                [(0.031, 0.057), (0.036, 0.058), (0.037, 0.059), (0.036, 0.061), (0.03, 0.061)],
            ),
        ]:
            self.surface(
                name,
                [
                    [self.point(r * cos(i * tau / 96), r * sin(i * tau / 96), depth) for i in range(96)]
                    for r, depth in profile
                ],
                mat,
                True,
            )
        for side in (-1, 1):
            for line in [
                [(108, 7), (111, 7), (116, 10), (116, 2), (111, 5), (108, 5), (108, 7)],
                [(118, 4), (119, 6), (118, 8)],
                [(120, 3), (121, 6), (120, 9)],
            ]:
                points = [(side * x * 0.001, z * 0.001) for x, z in line]
                self.cabin.tube(
                    "WheelHorn",
                    [
                        self.point(x, z, self.bulge(x, z) * (1 - abs(x / 0.148) ** 8) ** 0.37)
                        for x, z in points
                    ],
                    0.00047,
                    self.cabin.black,
                    self.hub,
                )
        self.surface(
            "LegendOval",
            [
                [
                    self.point(x, z, self.bulge(x, z) + lift)
                    for x, z in [
                        (0.020 * factor * cos(i * pi / 24), -0.106 + 0.0055 * factor * sin(i * pi / 24))
                        for i in range(48)
                    ]
                ]
                for factor, lift in [(0.91, -0.0009), (0.94, 0.00022), (1, 0.00038), (1.04, -0.0009)]
            ],
            self.cabin.black,
            True,
        )
        self.airbag_legend()
        for vertex in self.cabin.parts[-1].data.vertices:
            x = vertex.co.x
            z = vertex.co.dot(self.up) + 0.041
            d = vertex.co.dot(self.axis) - 0.0588 - z * 0.17
            vertex.co = self.point(x, z - 0.106, self.bulge(x, z - 0.106) + d + 0.00013) - self.hub

    def emblem(self):
        first = len(self.cabin.parts)
        super().emblem()
        for obj in self.cabin.parts[first:]:
            for v in obj.data.vertices:
                x = v.co.x
                z = v.co.dot(self.up) - 0.004
                depth = v.co.dot(self.axis)
                v.co = self.point(x * 1.26, z * 1.26, depth + 0.0006) - self.hub


def build(material, box):
    cabin = _Cabin(material, box)
    for sport, prefix in [(False, "Cabin_Wheel3"), (True, "Cabin_WheelSport")]:
        start = len(cabin.parts)
        wheel = _ThreeSpoke(cabin, True) if sport else _GTI(cabin)
        wheel.build()
        for obj in cabin.parts[start:]:
            obj.name = prefix + obj.name.removeprefix("Cabin_Wheel")
            obj.data.name = obj.name
    bpy.context.view_layer.update()
    return cabin.parts
