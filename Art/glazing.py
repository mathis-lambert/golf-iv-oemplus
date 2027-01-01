"""Laminated windscreen and heated hatch glass, in unscaled shell stations (mm).

A single pair of interfaces per pane. The frit, heater and multi-lip seal are
separate solids. The wipers use these same surface coordinates.
"""

from math import cos, sin, tau
import bpy
from mathutils import Vector
from coachwork import surface, outline
from sculpt import spline

# path station, half width, centre Y,Z, outer Y,Z. Upper return under roof.
FRONT = [
    (0, 666, -904, 902, -764, 911),
    (40, 655, -873, 926, -730, 938),
    (105, 637, -819, 964, -682, 973),
    (190, 617, -749, 1010, -615, 1020),
    (288, 593, -665, 1063, -547, 1070),
    (393, 569, -575, 1117, -469, 1123),
    (500, 546, -482, 1171, -395, 1171),
    (605, 522, -389, 1227, -316, 1221),
    (675, 506, -329, 1258, -267, 1241),
]
BACK = [
    (0, 648, 1920, 917, 1771, 921),
    (43, 638, 1895, 951, 1746, 953),
    (98, 620, 1861, 994, 1717, 991),
    (178, 597, 1811, 1056, 1675, 1045),
    (265, 574, 1754, 1125, 1629, 1104),
    (347, 550, 1700, 1189, 1588, 1162),
    (420, 529, 1650, 1245, 1553, 1212),
    (502, 510, 1595, 1301, 1529, 1251),
]


class Screen:
    def __init__(self, back):
        self.back = back
        stations = BACK if back else FRONT
        self.length = stations[-1][0]
        self.curves = [[(p[0], p[k]) for p in stations] for k in range(1, 6)]
        self.width = stations[0][1]
        self.tag = "WindscreenRear" if back else "Windscreen"
        self.thickness = 3.45 if back else 4.65

    def point(self, x, t):
        width, y, z, ey, ez = [spline(c, t) for c in self.curves]
        u = abs(x / width)
        bow = 0.28 * u**2 + 0.72 * u**4.6 if self.back else 0.53 * u**2 + 0.47 * u**4
        return Vector((x, y + (ey - y) * bow, z + (ez - z) * (0.27 * u**2 + 0.73 * u**4.5)))

    def uv(self, p):
        x, t = p
        return self.point(x * spline(self.curves[0], t) / self.width, t)

    def normal(self, p):
        u = self.uv(p + Vector((0.3, 0))) - self.uv(p - Vector((0.3, 0)))
        v = self.uv(p + Vector((0, 0.3))) - self.uv(p - Vector((0, 0.3)))
        return u.cross(v).normalized() * (-1 if self.back else 1)

    def frame(self):
        w, h = self.width, self.length
        r = 30 if self.back else 17
        # The corner arcs are tangent to the four straight parametric runs.
        border = []
        for i, (cx, cy) in enumerate([(w - r, r), (w - r, h - r), (-w + r, h - r), (-w + r, r)]):
            for j in range(9):
                a = tau * (i - 1 + j / 8) / 4
                border.append(Vector((cx + r * cos(a), cy + r * sin(a))))
            a = border[-1]
            b = Vector([(w, h - r), (-w + r, h), (-w, r), (w - r, 0)][i])
            count = 26 if i % 2 == 0 else 68
            border.extend(a.lerp(b, k / count) for k in range(1, count))
        return border

    def build(self, parts, rubber, enamel, copper):
        contour = self.frame()
        pane = bpy.data.materials["GlassTinted" if self.back else "Glass"]
        # Concentric outer edge loops converge onto a curved centre.
        center = Vector((0, self.length / 2))

        def loop(scale, depth):
            row = []
            for q in contour:
                p = center.lerp(q, scale)
                row.append(self.uv(p) + depth * self.normal(p))
            return row

        scales = [0.0001] + [i / 20 for i in range(1, 20)] + [0.993, 1]
        rows = [loop(s, 0) for s in scales] + [loop(s, -self.thickness) for s in reversed(scales)]
        parts.append(surface(self.tag + "_Pane", rows, pane, wrap=True, cap=True))
        # Bridge the cut edge and the paint flange with a dished, twin-lip extrusion.
        lip = [
            (-4, -9),
            (6, -14),
            (9, -7),
            (8, -1),
            (6.5, 0.4),
            (4.5, 0.7),
            (3.3, 0.2),
            (2.1, -1.7),
            (1.2, -1.6),
            (0.5, 0.9),
            (-0.2, 1.3),
            (-1.6, 1.3),
            (-3.1, 0.5),
            (-3.4, -0.4),
            (0, -2),
        ]
        seals, ink = [], []
        for p, out in outline(contour):
            point = self.uv(p)
            across = (point - self.uv(p - out)).normalized()
            n = self.normal(p)
            seals.append([point + across * u + n * v for u, v in lip])
            # Frit laid against the inner face. Wider, darker band at the bottom.
            low, high, edge = (35, 25, 28) if self.back else (34, 44, 26)
            # Map the entire rounded contour into an inset contour. This keeps
            # the arcs monotone even where the ink is wider than a corner radius.
            uv = Vector((p.x * (1 - edge / self.width), low + p.y * (1 - (low + high) / self.length)))
            ink.append(
                [
                    point + n * (-self.thickness + 0.15),
                    self.uv(uv) + self.normal(uv) * (-self.thickness + 0.3),
                ]
            )
        parts.append(surface(self.tag + "_EdgeRubber", seals, rubber, wrap=True, ring=True))
        parts.append(surface(self.tag + "_Ceramic", ink, enamel, ring=True))
        if self.back:
            self.heater(parts, copper)

    def heater(self, parts, copper):
        # A single batch of resistive tracks, both bus bars included.
        from wheels import geometry

        vertices, faces = [], []

        def ribbon(line, delta):
            for i, p in enumerate(line):
                for q in (p - delta, p + delta):
                    vertices.append((self.uv(q) - self.normal(q) * (self.thickness + 0.2)) * 0.001)
                j = len(vertices) - 2
                if i:
                    faces.append((j - 2, j - 1, j + 1, j))

        for i in range(12):
            ribbon([Vector((j * 620 / 36, 62 + i * 34.8)) for j in range(-36, 37)], Vector((0, 0.34)))
        for s in (-1, 1):
            ribbon([Vector((s * 619, 58 + i * 13)) for i in range(32)], Vector((1.35, 0)))
        parts.append(geometry(self.tag + "_Heater", vertices, faces, copper))


def build(parts, material, rubber):
    dark = material("WindowEnamel", (0.003, 0.0036, 0.0045), 0, 0.26)
    conductor = material("CopperTrack", (0.108, 0.048, 0.021), 0.49, 0.37)
    for rear in (False, True):
        Screen(rear).build(parts, rubber, dark, conductor)
