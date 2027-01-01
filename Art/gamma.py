"""Mk IV Gamma V, upper DIN drawer and Climatronic, in centre-stack millimetres."""

from math import cos, sin, tau, pi

import bpy
from mathutils import Vector
from climate import _Stack, _point
from wheels import geometry


def rounded(w, h, r):
    for i, (sx, sz) in enumerate(((1, 1), (-1, 1), (-1, -1), (1, -1))):
        for j in range(7):
            a = (i + j / 6) * pi / 2
            yield sx * (w * 0.5 - r) + r * cos(a), sz * (h * 0.5 - r) + r * sin(a)


class Panel(_Stack):
    def __init__(self, material, box):
        super().__init__(material, box)
        self.white = material("OEM_Silk", (0.57, 0.59, 0.56), 0, 0.51)
        self.lcd = material("OEM_Polarizer", (0.072, 0.087, 0.07), 0.06, 0.23)
        self.ink = material("OEM_LCDInk", (0.008, 0.013, 0.012), 0, 0.26)
        self.key = material("OEM_Satin", (0.021, 0.022, 0.025), 0.035, 0.37)
        self.black = material("OEM_Black", (0.008, 0.009, 0.01), 0.03, 0.44)
        self.inset = material("OEM_Slot", (0.0011, 0.0013, 0.0015), 0, 0.91)

    def lip(self, tag, x, z, rings, mat):
        verts, faces = [], []
        for w, h, r, y in rings:
            verts.extend(_point(x + u, y, z + v) for u, v in rounded(w, h, r))
        n = len(verts) // len(rings)
        for k in range(len(rings)):
            for i in range(n):
                a, b = k * n + i, k * n + (i + 1) % n
                faces.append((a, b, (b + n) % len(verts), (a + n) % len(verts)))
        self.parts.append(geometry("Cabin_" + tag, verts, faces, mat))

    def legend(self, text, x, z, size=3.9, y=-384.89, mat=None):
        self.text("Legend", text, x, y, z, size)
        if mat:
            self.parts[-1].data.materials[0] = mat

    def button(self, tag, x, z, w, h, text=None, size=3.9, radius=0.91):
        self.block(tag, (x, -387.5, z), (w, 5, h), self.key, radius)
        if text:
            self.legend(text, x, z, size)

    def stroke(self, coords, y, width=0.7, mat=None):
        # A continuous strip avoids coincident triangles on smooth curves.
        material = mat or self.white
        verts, faces = self.prints.setdefault(("Symbols", material), ([], []))
        points = [Vector(p) for p in coords]
        closed = (points[0] - points[-1]).length < 0.001
        if closed:
            points.pop()
        start = len(verts)
        for i, current in enumerate(points):
            a = (current - points[i - 1]).normalized() if i or closed else None
            b = (
                (points[(i + 1) % len(points)] - current).normalized()
                if i < len(points) - 1 or closed
                else None
            )
            tangent = ((a or b) + (b or a)).normalized()
            span = width * 0.5 / max(0.45, tangent.dot(a or b))
            normal = Vector((-tangent.y, tangent.x)) * span
            for x, z in (current - normal, current + normal):
                verts.append(_point(x, y, z))
            if i or closed:
                k = start + 2 * i
                prev = start + 2 * ((i - 1) % len(points))
                faces.append((prev, k, k + 1, prev + 1))

    def badge(self, x, z, r, depth=-386.86):
        def line(points):
            self.stroke([(x + a * r, z + b * r) for a, b in points], depth, 0.13 * r)

        line([(cos(i * tau / 44), sin(i * tau / 44)) for i in range(45)])
        line([(-0.46, 0.84), (0, 0.03), (0.46, 0.84)])
        line([(-0.85, 0.35), (-0.38, -0.72), (0, -0.08), (0.38, -0.72), (0.85, 0.35)])

    def digits(self, number, x, z, height, depth):
        # Tapered electrodes on the polarizer. Dots occupy the inter-digit gap.
        glyphs = ("abcdef", "bc", "abdeg", "abcdg", "bcfg", "acdfg", "acdefg", "abc", "abcdefg", "abcdfg")
        paths = {
            "a": (-1, 2, 1, 2),
            "b": (1, 2, 1, 0),
            "c": (1, 0, 1, -2),
            "d": (-1, -2, 1, -2),
            "e": (-1, 0, -1, -2),
            "f": (-1, 2, -1, 0),
            "g": (-1, 0, 1, 0),
        }
        verts, faces = self.prints.setdefault(("Symbols", self.ink), ([], []))
        scale = height * 0.25
        for char in number:
            if char == ".":
                self.stroke(
                    [(x - 1.6 * scale, z - 2.12 * scale), (x - 1.6 * scale, z - 1.69 * scale)],
                    depth,
                    0.39 * scale,
                    self.ink,
                )
                continue
            for key in glyphs[int(char)]:
                u, v, s, t = paths[key]
                dx, dz = (s - u) * 0.5, (t - v) * 0.5
                k = len(verts)
                for along, across in [
                    (0.09, 0),
                    (0.29, -0.19),
                    (1.71, -0.19),
                    (1.91, 0),
                    (1.71, 0.19),
                    (0.29, 0.19),
                ]:
                    a = u + along * dx - across * dz
                    b = v + along * dz + across * dx
                    verts.append(_point(x + (a + 0.07 * b) * scale, depth, z + b * scale))
                faces.append(tuple(range(k, k + 6)))
            x += 3.2 * scale

    def lcd_window(self, z, w, h):
        self.lip(
            "DisplaySeal",
            0,
            z,
            [
                (w + 6, h + 5, 1.3, -391),
                (w + 6, h + 5, 1.3, -387.4),
                (w + 5, h + 4, 1, -387),
                (w + 2.5, h + 2, 0.84, -387),
                (w, h, 0.57, -388.22),
                (w, h, 0.5, -391),
            ],
            self.black,
        )
        self.block("LiquidCrystal", (0, -389, z), (w + 1, 1.46, h + 0.84), self.lcd, 0.49)

    def finish_as(self, family):
        parts = super().finish()
        for obj in parts:
            obj.name = "Cabin_" + family + "_" + obj.name.removeprefix("Cabin_")
        return parts


class Gamma(Panel):
    def tray(self):
        self.lip(
            "Tray",
            0,
            701,
            [
                (180, 49, 3, -496),
                (188.6, 52.8, 2, -392),
                (188.6, 52.8, 2, -388.3),
                (188, 52.2, 2, -387.32),
                (186.6, 51, 2, -386.95),
                (178.8, 44, 2, -386.95),
                (177, 42.7, 2.1, -387.2),
                (175, 41.2, 2, -388.36),
                (174.4, 40.5, 2, -391),
                (171, 36, 2, -496),
            ],
            self.abs,
        )
        self.block("TrayRear", (0, -496, 701), (180, 3, 49), self.inset)
        self.block("TrayMat", (0, -444, 682), (170, 102, 2), self.inset)
        for i in range(6):
            self.block("TrayRib", (0, -394 - i * 2.7, 683.1), (166, 1, 0.48), self.black, 0.17)

    def station_keys(self):
        for i in range(6):
            self.button("Preset" + str(i + 1), (i - 2.5) * 17, 626.6, 16.42, 9.3, str(i + 1), 4.6)
        for x, name in zip((-85.8, -72.4, -59, 59, 72.4, 85.8), ("TIM", "", "RDS", "AS", "SFL", "SCAN")):
            self.button("Function" + name, x, 626.6, 12.86, 9.3, name, 3.38)
        for side in (-1, 1):
            x = side * 68.2
            self.button("Seek", x, 638.8, 31.5, 12.8)
            self.block("SeekRidge", (x, -384.88, 638.8), (0.55, 0.55, 6.3), self.abs, 0.24)
            for direction in (-1, 1):
                for i in [-1, 1] if side < 0 else [0]:
                    u = x + direction * 8.6 + i * 1.95
                    self.stroke(
                        [
                            (u + direction * r, 638.8 + v)
                            for r, v in [(-1.7, -1.7), (1.6, 0), (-1.7, 1.7), (-1.7, -1.7)]
                        ],
                        -384.89,
                        0.44,
                    )

    def controls(self):
        for side, labels in [(-1, ("TRE", "BAL", "BAS", "FAD")), (1, ("FM", "AM", "CD", "CC"))]:
            x = side * 71.8
            for i, label in enumerate(labels):
                dx, dz = (1 if i % 2 else -1), (1 if i < 2 else -1)
                self.button("Tone" + label, x + dx * 10.4, 658.8 + dz * 6.28, 20.18, 12.04)
                self.legend(label, x + dx * 14.75, 658.8 + dz * 8.22, 3.44)
                if side == 1 and dz == 1:
                    self.legend("1·2", x + dx * 15.3, 663.5, 2.7)
            self.dial(
                "Socket",
                x,
                658.8,
                [
                    (11.12, -388),
                    (11.1, -384.8),
                    (10.9, -384.4),
                    (10.4, -384.24),
                    (9.86, -384.36),
                    (9.52, -385),
                    (0, -385),
                ],
                self.dark,
            )
        self.dial(
            "Selector",
            71.8,
            658.8,
            [(9.27, -386), (9.3, -384), (9.12, -383.68), (8.76, -383.5), (0.05, -383.5)],
            self.key,
        )
        for l, z in [("TP", 660.7), ("SET", 657.05)]:
            self.legend(l, 71.8, z, 3.57, -383.4)
        self.dial(
            "Flutes",
            -71.8,
            658.8,
            [(8.18, -385), (8.38, -384), (8.38, -376.5), (8.18, -376.18)],
            self.black,
            True,
        )
        self.dial(
            "Volume",
            -71.8,
            658.8,
            [
                (8.14, -386),
                (8.44, -384),
                (8.44, -376),
                (8.32, -375.5),
                (7.98, -375.1),
                (7.4, -374.95),
                (6.7, -375.06),
                (6.1, -375.7),
                (0.03, -376.15),
            ],
            self.grip,
        )

    def deck(self):
        self.block("Base", (0, -396, 646.8), (189, 10, 53), self.black, 1.6)
        self.lip(
            "Fascia",
            0,
            646.8,
            [
                (188.9, 53, 1.9, -393),
                (188.9, 53, 1.9, -389.3),
                (188, 52.2, 1.7, -388.6),
                (185.6, 49.5, 1, -388.6),
                (185.6, 49.5, 1, -393),
            ],
            self.abs,
        )
        self.lip(
            "CassetteRim",
            15.4,
            660.5,
            [
                (71.2, 16.8, 1, -392),
                (71.2, 16.8, 1, -387.3),
                (70.8, 16, 0.91, -387),
                (68.5, 13.3, 0.52, -387),
                (67, 12, 0.46, -389),
                (67, 12, 0.46, -392),
            ],
            self.abs,
        )
        self.block("CassetteFlap", (15.4, -390.58, 661.76), (67, 2.21, 9.56), self.key, 0.46)
        self.badge(-9.2, 662, 2.1, -389.38)
        self.legend("VOLKSWAGEN", 9.4, 662.6, 3.13, -389.38)
        self.legend("SOUND SYSTEM", 9.4, 659.7, 1.78, -389.38)
        self.legend("GAMMA", 35.3, 661.8, 3.56, -389.38)
        for x in (-44, -33):
            self.button("TapeKey", x, 660.2, 10.34, 12.16)
        for x in (-34.45, -31.45):
            self.stroke(
                [
                    (x + u, 660.2 + v)
                    for u, v in [(-1.15, -1.52), (1.15, -1.52), (1.15, 1.52), (-1.15, 1.52), (-1.15, -1.52)]
                ],
                -384.91,
                0.37,
            )
        for x, d in [(-45.8, -1), (-42.25, 1)]:
            self.stroke(
                [(x + u, 660.2 + d * v) for u, v in [(-1.34, -1.1), (0, 1.1), (1.34, -1.1), (-1.34, -1.1)]],
                -384.91,
                0.41,
            )
        self.lcd_window(638.65, 95.3, 9.9)
        self.legend("FM1", -39, 638.6, 4.0, -388.18, self.ink)
        self.digits("98.5", -11, 638.6, 6.2, -388.18)
        self.legend("MHz", 9, 637.65, 3.4, -388.18, self.ink)
        self.legend("TP   RDS", 36, 638.6, 3.63, -388.18, self.ink)
        self.station_keys()
        self.controls()


class Climatronic(Panel):
    def fan(self, x, z, direction):
        for j in range(4):
            path = []
            for i in range(15):
                a, b = i * tau / 14, j * pi / 2
                u, v = 1.04 * cos(a), 1.52 + 1.48 * sin(a)
                path.append((x + u * cos(b) + v * sin(b), z + v * cos(b) - u * sin(b)))
            verts, faces = self.prints.setdefault(("Symbols", self.white), ([], []))
            start = len(verts)
            for u, v in path[:-1]:
                verts.append(_point(u, -384.88 + 0.005 * j, v))
            faces.append(tuple(range(start, len(verts))))
        self.stroke([(x + 5, z + 1.56 * direction), (x + 5, z - 1.42 * direction)], -384.89, 1.29)
        self.stroke(
            [(x + 4, z + 0.44 * direction), (x + 5, z + 1.56 * direction), (x + 6, z + 0.44 * direction)],
            -384.86,
            0.8,
        )

    def air(self, x, z, high):
        self.stroke(
            [(x + 2.6 + 0.56 * cos(i * tau / 12), z + 2.7 + 0.56 * sin(i * tau / 12)) for i in range(13)],
            -384.88,
            0.43,
        )
        self.stroke(
            [(x + 2.35, z + 1.45), (x + 1.47, z - 1.47), (x - 0.58, z - 1.18), (x - 2.4, z - 2.4)],
            -384.88,
            0.92,
        )
        u, v = (-0.3, 1.7) if high else (-2, -0.77)
        self.stroke([(x - 5, z + 1.7), (x - 3.52, z + 1.7), (x + u, z + v)], -384.88, 1.04)
        dx, dz = (1, 0) if high else (0.48, -0.88)
        self.stroke(
            [(x + u - dx + dz, z + v - dz - dx), (x + u, z + v), (x + u - dx - dz, z + v - dz + dx)],
            -384.85,
            0.69,
        )

    def build(self):
        wood = bpy.data.materials.get("Cabin_DoorWood") or self.abs
        self.block("Ashtray", (0, -396, 529.4), (188, 12, 39), self.black, 2.4)
        self.block("AshLid", (0, -390, 529.3), (183, 6, 36), wood, 2.2)
        self.block("AshPull", (0, -386.7, 545.1), (43, 3.8, 3.6), self.key, 1.5)
        self.block("Support", (0, -395, 582.7), (190, 9, 64.4), self.black, 2.5)
        self.block("Control", (0, -390, 582.7), (185.8, 6, 61.3), self.abs, 2.4)
        self.lip(
            "DisplayBezel",
            0,
            592.2,
            [
                (129, 19, 1.3, -390),
                (129, 19, 1.3, -386.8),
                (128, 18, 1, -386.4),
                (125, 15.95, 0.72, -386.4),
                (123, 15, 0.53, -386.86),
                (123, 15, 0.53, -390),
            ],
            self.abs,
        )
        self.block("Display", (0, -387.47, 592.2), (124, 1.2, 15.5), self.lcd, 0.39)
        self.digits("19", -56, 592.4, 6.9, -386.76)
        self.legend("°", -46.3, 594.7, 4.2, -386.76, self.ink)
        self.legend("OUTSIDE", -35, 592.38, 3.6, -386.76, self.ink)
        self.digits("22.0", 20.5, 592.4, 8.5, -386.76)
        self.legend("°", 38.7, 595.4, 5.3, -386.76, self.ink)
        self.legend("AUTO", 51.2, 592.3, 4.2, -386.76, self.ink)
        for i in range(5):
            self.stroke([(-15 + i * 2.7, 589.9), (-15 + i * 2.7, 591.3 + i)], -386.77, 1.8, self.ink)
        self.badge(-58.5, 578.5, 2.65)
        self.legend("CLIMAtronic", -41.3, 579.52, 4.65, -386.87)
        for x in (-78, 78):
            self.block("SensorDuct", (x, -386.8, 576.2), (21.7, 1, 13.2), self.inset, 0.5)
            for i in range(-2, 3):
                self.block("GrilleFin", (x + i * 5.36, -386.37, 576.2), (0.84, 1.66, 13), self.abs, 0.25)
            for i in range(6):
                self.block("GrilleLouvre", (x, -386.2, 569.91 + i * 2.54), (22, 1.48, 0.76), self.abs, 0.24)
            self.button("Defrost" if x < 0 else "Auto", x, 592.2, 21.52, 15.2, "AUTO" if x > 0 else None, 5.08)
        self.stroke(
            [
                (-81.8, 594.7),
                (-80, 595.23),
                (-78, 595.46),
                (-76, 595.23),
                (-74.2, 594.7),
                (-76.12, 590.41),
                (-78, 590.75),
                (-79.88, 590.41),
                (-81.8, 594.7),
            ],
            -384.87,
            0.5,
        )
        for x in (-79.15, -78, -76.85):
            self.stroke([(x + 0.14 * sin(i * 0.81), 589.48 + i * 0.46) for i in range(11)], -384.87, 0.45)
        for i, name in enumerate(["Recirc", "Down", "Up", "Vent", "Foot", "Cold", "Heat", "Econ"]):
            x = (i - 3.5) * 22.2
            self.button(name, x, 562, 21.56, 13.2, "ECON" if i == 7 else None, 4.5)
            if i in (1, 2, 5, 6):
                self.block(
                    "Tactile",
                    (x + (2.2 if i % 2 else -2.2), -384.98, 558.2),
                    (16.88, 0.68, 0.6),
                    self.key,
                    0.26,
                )
            if i in (5, 6):
                self.block(
                    "Square", (x, -384.91, 562.8), (3.8, 0.29, 3.8), self.hot if i == 6 else self.cold, 0.13
                )
            elif i in (1, 2):
                self.fan(x - 2, 562.74, -1 if i == 1 else 1)
            elif i in (3, 4):
                self.air(x + 0.8, 562.47, i == 3)
            elif i == 0:
                self.stroke(
                    [(x + 4 * cos(i * 0.21), 562.4 + 2.2 * sin(i * 0.21)) for i in range(9, 30)], -384.88, 0.96
                )
                self.stroke([(x - 2.4, 565.74), (x - 0.7, 564.62), (x - 2, 563.8)], -384.86, 0.9)


def build(material, box):
    radio = Gamma(material, box)
    radio.tray()
    radio.deck()
    unit = Climatronic(material, box)
    unit.build()
    return radio.finish_as("Gamma") + unit.finish_as("Climatronic")
