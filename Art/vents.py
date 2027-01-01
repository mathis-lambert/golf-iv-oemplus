"""Golf IV air outlets. All sections in mm, +Y faces the passengers."""

from math import cos, sin, pi, tau
from mathutils import Vector, Matrix
from sculpt import skin, spline, PLAN, CAMBER

from wheels import geometry


def _loop(x, w, h, radius, depth, join=0):
    """Sample the straight runs too, so the insert follows the fascia camber."""
    points = []
    for i, (sx, sz) in enumerate(((1, 1), (-1, 1), (-1, -1), (1, -1))):
        r = 0.02 if join and sx == join else radius
        u, v = x + sx * (w / 2 - r), sz * (h / 2 - r)
        for k in range(7):
            a = (i + k / 6) * pi / 2
            points.append((u + r * cos(a), depth, v + r * sin(a)))
        u, _, v = points[-1]
        for k in range(1, 12):
            dx = -sx * (w - r - (0.02 if join and -sx == join else radius)) if i % 2 == 0 else 0
            dz = -sz * (h - 2 * r) if i % 2 == 1 else 0
            points.append((u + k * dx / 12, depth, v + k * dz / 12))
    return points


def side_point(hand, x, y, z):
    """Local coordinates shared by the grille and its seat in the soft pad."""
    u = hand * x
    rake = 0.048 if hand > 0 else 0.172
    x += hand * (596 - rake * z)
    plan = 55 + 0.139 * u if hand > 0 else 37 + 0.033 * u
    camber = (5 if hand > 0 else -6.5) - 0.071 * u
    y += plan - spline(PLAN, x)
    z += 0.85 * (camber - spline(CAMBER, x))
    return Vector((x, y - 424 - 0.130 * z - 0.0014 * z * z, z + 837))


def form_sockets(rows, slices, center):
    """Form both pockets directly in the crown grid, with a continuous rolled lip."""
    # Each ring uses one row and column of the skin on each side. The two
    # innermost returns clear the full depth of the thumbwheel (50 mm).
    rings = [
        # Half width, half height, corner radius, depth and blend into pad.
        (76, 52, 12, -0.5, 0.26),
        (72, 47, 10, -0.2, 0.72),
        (68, 43.5, 9.5, -0.25, 1),
        (66.3, 41.8, 8.3, -0.42, 1),
        (65.4, 40.9, 7.4, -0.94, 1),
        (64.95, 40.45, 6.95, -1.72, 1),
        (64.85, 40.35, 6.85, -3.2, 1),
        (64.85, 40.35, 6.85, -61, 1),
    ]
    for hand in (-1, 1):
        middle = slices.index(595 * hand)
        for i in range(-16, 17):
            for j in range(-13, 14):
                k = min(16 - abs(i), 13 - abs(j))
                if k >= len(rings):
                    u, v, depth, weight = i * 7.3, j * 7, -62, 1
                else:
                    w, h, radius, depth, weight = rings[k]
                    a, b = 16 - k, 13 - k
                    # Three steps to the midpoint of each quadrant.
                    u = (w - radius) * abs(i) / (a - 3)
                    v = (h - radius) * abs(j) / (b - 3)
                    if abs(i) >= a - 3 and abs(j) >= b - 3:
                        angle = (3 + abs(j) - b - abs(i) + a) * pi / 12
                        u = w - radius + radius * cos(angle)
                        v = h - radius + radius * sin(angle)
                    elif abs(i) == a:
                        u = w
                    else:
                        v = h
                    u, v = u if i > 0 else -u, v if j > 0 else -v
                row = rows[middle + i]
                point = side_point(hand, u, depth, v)
                row[center + j] = Vector(row[center + j]).lerp(point, weight)


class _Outlet:
    def __init__(self, owner, hand=0):
        self.parts = owner.parts
        self.hand = hand
        if hand:
            self.prefix = "Cabin_DashOutlet" + ("L" if hand > 0 else "R")
            self.trim, self.vane, self.shadow, self.ink = owner.vent, owner.fin, owner.gap, owner.ink
        else:
            self.prefix = "Cabin_Air"
            self.trim, self.vane, self.shadow, self.ink = owner.abs, owner.soft, owner.dark, owner.white

    def point(self, x, y, z):
        if self.hand:
            return side_point(self.hand, x, y, z)
        x *= 1 - 0.00032 * z
        return Vector((x, y - 389 - 0.109 * z - 0.00022 * x * x, z + 837))

    def solid(self, name, rows, material, pivot=(0, 0, 0), ring=False):
        origin = self.point(*pivot)
        # Keep the pivot on the installed part after the fascia is formed.
        pivot = skin(*origin) if self.hand else origin * 0.001
        points = [self.point(*p) * 0.001 - pivot for row in rows for p in row]
        n, m = len(rows[0]), len(rows)
        faces = []
        for i in range(m if ring else m - 1):
            a, b = n * i, n * ((i + 1) % m)
            for k in range(n):
                j = (k + 1) % n
                faces.append((a + k, a + j, b + j, b + k))
        if not ring:
            faces += [tuple(range(n)), tuple(range(len(points) - n, len(points)))]
        obj = geometry(self.prefix + name, points, faces, material)
        obj.location = pivot
        obj.data.set_sharp_from_angle(angle=0.60)
        self.parts.append(obj)
        return obj

    def rim(self, hand, x, w, h, back):
        # A small bevel on the shared vertical edge keeps the last two
        # coplanar loops from folding over one another beside the thumbwheel.
        rows = []
        for d, r, depth in [
            (0, 6, back),
            (0, 6, -1.2),
            (0.14, 5.86, -0.65),
            (0.52, 5.48, -0.21),
            (1.2, 4.8, 0),
            (1.56, 4.44, 0),
        ]:
            seam = 0.22 * d if self.hand else 0
            rows.append(_loop(x - hand * (d - seam) / 2, w - d - seam, h - 2 * d, r, depth, -hand))
        rows.append(_loop(x - hand * 0.78, w - 2.36, h - 3.92, 4.04, 0, -hand))
        return rows

    def surround(self, hand):
        # The inboard edge of each surround meets the thumbwheel flush.
        outer = 64 if self.hand else 109
        inner = -47 if self.hand else 6
        x = hand * (outer + inner) / 2
        w, h = outer - inner, 79 if self.hand else 74
        rows = self.rim(hand, x, w, h, -24)
        rows.extend(
            _loop(x, w - 2 * d, h - 2 * d - 6, r, y)
            for d, r, y in [
                (3.55, 3.95, 0),
                (3.85, 3.65, 0),
                (4.38, 3.12, -0.18),
                (4.72, 2.78, -0.60),
                (4.8, 2.7, -1.18),
                (4.8, 2.7, -24),
            ]
        )
        self.solid("Bezel", rows, self.trim, ring=True)
        if self.hand:
            # The black rear flange bears on the pocket walls behind the
            # visible reveal. Leave the thumbwheel's full travel unobstructed.
            rows = [
                _loop(0, 130, 81, 7, -23.8),
                _loop(0, 130, 81, 7, -18.5),
                _loop(0, 127.5, 78.5, 5.75, -18.5),
                _loop(0, 127.5, 78.5, 5.75, -23.8),
            ]
            self.solid("Seat", rows, self.shadow, ring=True)
        self.solid("Throat", [_loop(x, w - 9, h - 15, 3, -23), _loop(x, w - 9, h - 15, 3, -20)], self.shadow)
        # Pitch adjustment moves the entire six-blade cassette on its trunnions.
        w, h = w - 11.4, h - 17.4
        axis = (x, -10, 0)
        rows = [
            _loop(x, w - 2 * d, h - 2 * d, r, depth)
            for d, r, depth in [
                (0, 3, -13),
                (0, 3, -2.35),
                (0.24, 2.76, -1.86),
                (0.80, 2.2, -1.67),
                (1.85, 1.7, -1.67),
                (2.35, 1.2, -1.95),
                (2.45, 1.1, -2.38),
                (2.45, 1.1, -13),
            ]
        ]
        cage = self.solid("Cassette", rows, self.vane, axis, ring=True)
        # The longitudinal fins start behind the trailing edges.
        for i in range(-2, 3):
            u = x + i * (w - 5) / 6
            rows = [
                [
                    (u + dx, depth, z)
                    for dx, depth in [
                        (-0.65, -19.8),
                        (-0.65, -13.7),
                        (-0.41, -13.3),
                        (0, -13.2),
                        (0.41, -13.3),
                        (0.65, -13.7),
                        (0.65, -19.8),
                    ]
                ]
                for z in (-h / 2 + 2, 0, h / 2 - 2)
            ]
            self.solid("Guide", rows, self.trim, (u, -16, 0))
        for i in range(6):
            v = (i - 2.5) * (h - 4.9) / 7
            rows = []
            for j in range(17):
                u = x + (j / 16 - 0.5) * (w - 4.7)
                rows.append(
                    [
                        (u, depth, v + dz)
                        for depth, dz in [
                            (-12.9, -0.49),
                            (-5.4, -0.79),
                            (-2.6, -0.78),
                            (-2.14, -0.69),
                            (-1.91, -0.44),
                            (-1.91, 0.37),
                            (-2.09, 0.61),
                            (-2.55, 0.76),
                            (-5.4, 0.77),
                            (-12.9, 0.52),
                        ]
                    ]
                )
            slat = self.solid("Louvre", rows, self.vane, axis)
            slat.parent = cage
            slat.matrix_parent_inverse = Matrix.Translation(-cage.location)
        self.roller("Cursor", x, -6.5, 9.5, 5, True, cage)

    def roller(self, name, x, y, radius, width, horizontal=False, parent=None):
        # Knurling changes the silhouette. No bump texture or pasted label.
        rows = []
        teeth = 40 if horizontal else 84
        for i in range(4 * teeth):
            a = i * tau / (4 * teeth)
            row = []
            for k in range(4 * width + 1):
                u = k / 4 - width / 2
                bump = 0.25 if i % 4 in (1, 2) and k % 4 in (1, 2) else 0
                r = radius + bump - 0.6 * (u * 2 / width) ** 6
                dx, dz = (r * sin(a), u) if horizontal else (u, r * sin(a))
                row.append((x + dx, y + r * cos(a), dz))
            rows.append(row)
        # Sweep from one cap to the other, closing the drum around its shaft.
        part = self.solid(name, list(zip(*rows)), self.trim, (x, y, 0))
        if parent:
            part.parent = parent
            part.matrix_parent_inverse = Matrix.Translation(-parent.location)
        return part

    def regulator(self):
        x = -self.hand * 55.5
        w, h = (17, 79) if self.hand else (12, 74)
        if self.hand:
            rows = self.rim(-self.hand, x, w, h, -21)
        else:
            rows = [
                _loop(x, w, h - 2 * d, 0.02, depth)
                for d, depth in [(0, -21), (0, -1.2), (0.14, -0.65), (0.52, -0.21), (1.2, 0), (1.56, 0)]
            ]
        rows += [
            _loop(x, 11.1, 37.5, 3.25, 0),
            _loop(x, 10.6, 37, 3, 0),
            _loop(x, 9.3, 36, 2.7, -0.45),
            _loop(x, 9, 35, 2.6, -1.6),
            _loop(x, 9, 35, 2.6, -21),
        ]
        self.solid("Spine", rows, self.trim, ring=True)
        self.solid("Well", [_loop(x, 9.4, 36, 2, -20), _loop(x, 9.4, 36, 2, -16)], self.shadow)
        roll = self.roller("Regulator", x, -23, 27, 8)
        rows = [
            [
                (x + u, -23 + r * cos(-0.44 + d), r * sin(-0.44 + d))
                for r, d in [(26, -0.016), (27.3, -0.016), (27.3, 0.016), (26, 0.016)]
            ]
            for u in (-3.5, 3.5)
        ]
        marker = self.solid("Index", rows, self.ink, (x, -23, 0))
        marker.parent = roll
        marker.matrix_parent_inverse = Matrix.Translation(-roll.location)
        # Zero and airflow symbols above and below the thumbwheel.
        rows = [
            [(x + 1.6 * r * cos(tau * i / 28), y, -21 + 2.18 * r * sin(tau * i / 28)) for i in range(28)]
            for r, y in [(1, -0.1), (1, 0.10), (0.63, 0.10), (0.63, -0.1)]
        ]
        self.solid("Zero", rows, self.ink, ring=True)
        for v in (20, 21.5, 23):
            rows = [
                [
                    (x + u, y, v + d + 0.38 * sin(u))
                    for d, y in [(-0.23, -0.1), (-0.23, 0.12), (0.23, 0.12), (0.23, -0.1)]
                ]
                for u in [i * 0.5 for i in range(-5, 6)]
            ]
            self.solid("Flow", rows, self.ink)


def center(stack):
    outlet = _Outlet(stack)
    for hand in (-1, 1):
        outlet.surround(hand)
    outlet.regulator()


def side(dash, side):
    from dashboard import _deck, _sweep

    outlet = _Outlet(dash, side)
    outlet.surround(side)
    outlet.regulator()
    # Corner demister in the separate upper skin.
    x = side * 598
    for i in range(5):
        rows = []
        for j in range(25):
            u = x + side * (j / 24 - 0.5) * (69 - abs(i - 2) * 5)
            y = -573 - i * 9 + side * (u - x) * 0.37
            h = _deck(u, 921 - (y + 553 - _sweep(u)) * 0.049) + 1.2
            rows.append(
                [
                    (u, y + d, h + k)
                    for d, k in [(-2, -3), (-2.2, -0.12), (-1.7, 0.3), (1.8, 0.3), (2.2, -0.3), (2, -3)]
                ]
            )
        dash.grid("CornerDemist", rows, dash.gap, True, True)
