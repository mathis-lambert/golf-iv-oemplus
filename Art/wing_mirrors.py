"""Golf 1J, left-hand drive. Mirror glass and housings in installed millimetres.

The support, cap and smaller passenger mirror follow the contours documented in
refs-retroviseurs.md. The sail is drawn on the unscaled door surface so the return
can be fitted to both door variants before components applies the body transform.
"""

from math import cos, sin, radians
from mathutils import Vector
from coachwork import surface, path, outline
from side_glass import width
from sculpt import smooth


def on_door(sign, x, y, z):
    # Undo the body registration applied in components.py. Catalogue sizes are
    # installed dimensions in the plane of the mirror, not X or Z projections.
    return Vector((sign * x / 1.029, y, (z - 48) / 1.03))


def sail_face(y, z):
    # The waist of the steel skin stands proud of the run by 5–10 mm.
    # The upper return blends back into the A-pillar.
    return width(y, z, False) + 11 - 13 * smooth(810, 995, z)


def mounting_plate(sign, satin, rubber):
    """Wrap the door reveal and the toe of the waist seal. No flat back sheet."""
    hoop = path(
        [
            (-701, 820),
            (-688, 809),
            (-644, 807),
            (-553, 810),
            (-499, 812),
            (-485, 816),
            (-480, 829),
            (-480, 910),
            (-481, 997),
            (-486, 1029),
            (-495, 1030),
            (-519, 1012),
            (-582, 958),
            (-642, 903),
            (-690, 854),
        ],
        5,
    )
    label = "WingMirror_" + ("L" if sign > 0 else "R")
    center = Vector((-557, 867))

    def row(fraction, dx):
        row = []
        for p in hoop:
            y, z = center.lerp(p, fraction)
            x = sail_face(y, z) + dx
            row.append((sign * x, y, z))
        return row

    rows = [
        row(f, d)
        for f, d in (
            (0.02, -23),
            (0.86, -23),
            (1, -22),
            (1, -4),
            (0.997, -2),
            (0.985, -0.8),
            (0.95, 0.4),
            (0.83, 1.8),
            (0.65, 3.8),
            (0.45, 5),
            (0.2, 5.7),
            (0.02, 5.9),
        )
    ]
    plate = surface(label + "_Sail", rows, satin, wrap=True, cap=True)
    seal = surface(
        label + "_Seal",
        [
            row(f, d)
            for f, d in (
                (1.01, -20),
                (1.022, -7),
                (1.02, -3.6),
                (1.012, -2.4),
                (0.995, -2),
                (0.98, -3),
                (0.98, -20),
            )
        ],
        rubber,
        wrap=True,
        ring=True,
    )
    return [plate, seal]


# Unscaled control points follow each backing plate separately, starting at
# the split line on the inboard edge and proceeding around the lower rim.
LEFT = [
    (7, 26),
    (10, 15),
    (16, 6),
    (26, 1.5),
    (48, 0),
    (110, 2),
    (148, 4),
    (164, 7),
    (171, 13),
    (173, 23),
    (173, 36),
    (171, 56),
    (164, 75),
    (155, 85),
    (141, 91),
    (111, 97),
    (68, 101.5),
    (34, 103),
    (14, 102),
    (5.5, 98),
    (1.5, 90),
    (0, 75),
    (2.3, 49),
]
RIGHT = [
    (4, 26),
    (6.5, 14),
    (11, 6),
    (19, 1.5),
    (33, 0),
    (79, 0.3),
    (103, 1.3),
    (117, 4),
    (123, 10),
    (125, 22),
    (125, 35),
    (122, 57),
    (116, 75),
    (108, 84),
    (95, 90),
    (72, 95),
    (41, 99),
    (20, 100),
    (9, 99),
    (3.5, 96),
    (1, 89),
    (0, 75),
    (1.2, 50),
]


class Mirror:
    def __init__(self, sign):
        self.sign = sign
        self.label = "WingMirror_" + ("Left" if sign > 0 else "Right") + "_"
        template = LEFT if sign > 0 else RIGHT
        self.w, self.h = (173, 103) if sign > 0 else (125, 100)
        self.center = (912, -459, 992) if sign > 0 else (893, -462, 991)
        self.lens_angle = radians(22.8 if sign > 0 else 32.2)
        self.pitch = radians(6.8 if sign > 0 else 4.4)
        self.shell_angle = radians(20 if sign > 0 else 28.5)
        self.depth = 112 if sign > 0 else 108
        self.radius = 2200 if sign > 0 else 1450
        contour = path(template, 4)
        lo = Vector(map(min, zip(*contour)))
        hi = Vector(map(max, zip(*contour)))
        contour = [
            Vector((self.w * ((u - lo.x) / (hi.x - lo.x) - 0.5), self.h * ((v - lo.y) / (hi.y - lo.y) - 0.5)))
            for u, v in contour
        ]
        self.outline = list(outline(contour))
        self.split = 9 * 4

    def position(self, u, v, d, glass=False):
        a, b = (self.lens_angle, self.pitch) if glass else (self.shell_angle, 0)
        x, y, z = self.center
        forward = d * cos(b) + v * sin(b)
        return on_door(
            self.sign,
            x + u * cos(a) + forward * sin(a),
            y + u * sin(a) - forward * cos(a),
            z + v * cos(b) - d * sin(b),
        )

    def point(self, p, depth, glass=False):
        return self.position(p.x, p.y, depth, glass)

    def curvature(self, u, v):
        # The outer zone of the driver glass progressively widens the field.
        edge = max(u - 32, 0) if self.sign > 0 else 0
        return (u * u + v * v) / (2 * self.radius) + edge * edge / 1500

    def glass(self, mat):
        def row(scale, offset, depth):
            points = []
            for p, n in self.outline:
                u, v = scale * p + offset * n
                points.append(self.position(u, v, self.curvature(u, v) + depth, True))
            return points

        rows = [row(i / 12, -1.7 * i / 12, 0) for i in range(1, 13)]
        rows += [
            row(1, offset, d)
            for offset, d in ((-1.42, 0.09), (-1.25, 0.25), (-1.20, 0.53), (-1.20, 2.4), (-1.6, 2.6))
        ]
        rows += [row(i / 5, -1.6 * i / 5, 2.6) for i in (4, 3, 2, 1)]
        return surface(self.label + "Glass", rows, mat, wrap=True, cap=True)

    def carrier(self, mat):
        rows = []
        for offset, depth in (
            (-3.5, 2.3),
            (-1.26, 2.3),
            (-1.26, 0),
            (-1.15, -0.28),
            (-0.74, -0.45),
            (-0.37, -0.4),
            (0, 0.12),
            (0, 5),
            (-1, 6),
        ):
            row = []
            for p, n in self.outline:
                u, v = p + offset * n
                row.append(self.position(u, v, self.curvature(u, v) + depth, True))
            rows.append(row)
        rows.extend(
            [[self.point(p * f, d) for p, n in self.outline] for f, d in ((0.91, 17), (0.84, 21), (0.25, 23))]
        )
        return surface(self.label + "Backing", rows, mat, wrap=True, cap=True)

    def aspheric_mark(self, mat):
        # The break on a Mk4 aspherical glass is a fine vertical mark.
        rows = []
        for v in range(-46, 44, 2):
            rows.append(
                [
                    self.position(u, v, self.curvature(u, v) + d, True)
                    for u, d in ((31.8, 0.06), (31.8, -0.04), (32.2, -0.04), (32.2, 0.06))
                ]
            )
        return surface(self.label + "Aspheric", rows, mat, wrap=True, cap=True)

    def lip(self, offset, d):
        points = []
        for p, n in self.outline:
            u, v = p + offset * n
            bevel = -2.7 * v / self.h - 1.6 * u / self.w
            points.append(self.position(u, v, d + bevel))
        return points

    def bezel(self, black):
        # The return is black and recessed behind the painted lip.
        throat = [
            self.lip(o, d)
            for o, d in ((1.2, 17), (1.2, -7.2), (1.4, -8.4), (1.9, -8.6), (2.1, -8.4), (2.2, 21))
        ]
        throat.extend([[self.point(p * 0.88, d) for p, n in self.outline] for d in (22, 17)])
        return surface(self.label + "InnerLip", throat, black, wrap=True, ring=True)

    def skin(self, k, d):
        # Shift the pole inboard with a zero derivative at the nose. The rounded
        # rectangle at the lens gradually relaxes into an ellipse towards the front.
        t = 1 - k * k
        row = []
        for p, n in self.outline:
            u, v = p + 9.5 * n
            u, v = u / (self.w / 2 + 9.5), v / (self.h / 2 + 9.5)
            ellipse = (u * u + v * v) ** 0.5
            w = k * (1 + 0.68 * t * (1 / ellipse - 1))
            x = (w * u - 0.31 * t) * (self.w / 2 + 9.5)
            z = w * v * (self.h / 2 + 9.5) - 22 * (1 - k)
            bevel = (-2.7 * v * 0.6 - 1.6 * u * 0.55) * k
            row.append(self.position(x, z, d * self.depth / 100 + bevel))
        return row

    def housing(self, paint, satin, black):
        rows = [
            self.lip(o, d)
            for o, d in (
                (2, 31),
                (2, -9),
                (2.6, -12.1),
                (3.2, -13),
                (4.1, -13.6),
                (5.3, -13.7),
                (6.6, -13.35),
                (7.7, -12.4),
                (8.3, -11),
                (8.8, -8),
                (9.1, -4),
                (9.3, 0),
                (9.43, 5),
            )
        ]
        rows.extend(
            self.skin(k, d)
            for k, d in (
                (1, 10),
                (0.999, 15),
                (0.996, 21),
                (0.986, 28),
                (0.97, 35),
                (0.95, 42),
                (0.917, 50),
                (0.867, 59),
                (0.808, 67),
                (0.744, 74),
                (0.668, 80),
                (0.588, 85),
                (0.492, 90),
                (0.393, 94),
                (0.286, 97),
                (0.183, 98.8),
                (0.091, 99.7),
                (0.045, 99.92),
                (0.012, 100),
            )
        )
        cap = surface(self.label + "Cap", rows, paint, wrap=True, cap=True)

        # A separate skirt follows the cap surface up to the parting line. Its rim
        # is folded inward, so no light passes between the two pieces.
        def skirt(start, stop, offset, label, mat):
            sections = []
            for j in range(start, stop):
                row = rows[j]
                outward = []
                inward = []
                for i, p in enumerate(row[: self.split + 1]):
                    along = row[i + 1] - row[i - 1]
                    depth = rows[min(j + 1, len(rows) - 1)][i] - rows[j - 1][i]
                    n = self.sign * along.cross(depth).normalized()
                    weight = 0.6 if i in (0, self.split) else 1
                    outward.append(p + weight * offset * n)
                    inward.append(p - 0.19 * n)
                sections.append(outward + inward[::-1])
            return surface(self.label + label, sections, mat, wrap=True, cap=True)

        seam = skirt(13, len(rows), 0.29, "Seam", black)
        base = skirt(14, len(rows), 0.64, "Base", satin)
        return [cap, seam, base]

    def build(self, paint, satin, black, blue):
        parts = [self.glass(blue), self.carrier(black), self.bezel(black)]
        parts.extend(self.housing(paint, satin, black))
        if self.sign > 0:
            parts.append(self.aspheric_mark(black))
        parts.extend(mounting_plate(self.sign, satin, black))
        parts.extend(self.support(paint, satin, black))
        return parts

    def support(self, paint, satin, black):
        """Moulded support. Its broad end follows the pressed door, narrowing under the cap."""

        def sweep(name, stations, mat):
            section = path(
                [
                    (-1, 0),
                    (-0.91, -0.6),
                    (-0.58, -0.92),
                    (-0.18, -1),
                    (0.48, -0.94),
                    (0.87, -0.69),
                    (1, -0.28),
                    (0.97, 0.41),
                    (0.71, 0.81),
                    (0.13, 1),
                    (-0.57, 0.96),
                    (-0.89, 0.66),
                ],
                3,
            )
            rows = []
            for x, y, z, wide, tall, tilt in stations:
                row = []
                for u, v in section:
                    py, pz = y + wide * u, z + tall * v
                    px = x + v * tilt
                    if name == "Support":
                        panel_z = (pz - 48) / 1.03
                        seat = 1.029 * (sail_face(py, panel_z) + 5)
                        power = smooth(797, 766, x)
                        px = (1 - power) * px + power * (seat + x - 774)
                    row.append(on_door(self.sign, px, py, pz))
                rows.append(row)
            return surface(self.label + name, rows, mat, wrap=True, cap=True)

        root = [
            (766, -559, 946, 67, 55, -19),
            (770, -559, 946, 67, 55, -19),
            (773, -559, 946, 65, 53, -19),
            (775, -559, 946, 62, 50, -18),
            (778, -559, 946, 59, 46, -17),
            (781, -559, 945, 55, 40, -16),
            (783, -559, 945, 53, 37, -15),
            (786, -559, 945, 49, 32, -13),
            (790, -559, 945, 45, 27, -10),
            (795, -559, 945, 41, 23, -8),
            (800, -559, 945, 39, 21, -5),
            (805, -558, 945, 38, 20, -4),
            (810, -557, 945, 37.5, 19.5, -3),
            (813, -557, 945, 37, 19, -3),
            (814, -557, 945, 36, 18, -3),
        ]
        arm = [
            (815, -557, 945, 36, 18, -3),
            (817, -557, 945, 37, 19, -3),
            (821, -557, 945.3, 37.3, 19.2, -3),
            (825, -557, 946, 37.5, 19.4, -2.8),
            (829, -557, 947, 37.8, 19.8, -2.5),
            (833, -557, 948, 37.8, 20.2, -2.2),
            (838, -557, 949, 37.5, 20.8, -1.7),
            (843, -556, 950, 37, 21.5, -1),
            (848, -555, 951, 36, 22.4, -0.5),
            (854, -553, 952, 34.5, 23, 0),
            (861, -550, 954, 33, 24, 0),
            (868, -547, 957, 31.5, 25, 0),
            (876, -545, 962, 29, 25, 0),
            (882, -543, 970, 26, 22, 0),
            (889, -541, 979, 22, 18, 0),
        ]
        upper = [
            (790, -558, 956, 26, 10, -4),
            (791, -558, 957, 29, 11, -4),
            (793, -558, 958, 31, 11.3, -4),
            (796, -558, 959, 32, 11.5, -3.8),
            (802, -558, 959.3, 33, 11.3, -3.4),
            (807, -558, 960, 34, 11.2, -3),
            (813, -558, 961, 35, 11.5, -3),
            (819, -558, 962, 35.6, 12.5, -3),
            (824, -557, 963, 36, 14, -2.6),
            (829, -556, 964, 36, 15.7, -2),
            (834, -555, 965.5, 35.7, 17.4, -1),
            (840, -554, 967, 34.8, 19, 0),
            (846, -553, 969, 33.6, 21, 0),
            (853, -552, 973, 31, 22, 0),
            (859, -550, 977, 28, 22, 0),
            (866, -548, 984, 24, 21, 0),
            (877, -547, 993, 19, 15, 0),
        ]
        groove = [(811, -557, 945, 36, 18, -3), (819, -557, 945, 36, 18, -3)]
        return [
            sweep("Support", root, satin),
            sweep("PivotGasket", groove, black),
            sweep("Arm", arm, satin),
            sweep("Bridge", upper, paint),
        ]


def build(material, cap, rubber):
    satin = material("WingMirror_SatinBlack", (0.012, 0.012, 0.013), 0, 0.51)
    blue = material("WingMirror_BlueGlass", (0.59, 0.71, 0.83), 1, 0.018)
    return [o for s in (1, -1) for o in Mirror(s).build(cap, satin, rubber, blue)]
