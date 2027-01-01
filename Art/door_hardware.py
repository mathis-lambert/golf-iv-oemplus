"""Interior hardware. Each switch is a separate moving part on its carrier."""

from math import cos, sin, tau
from mathutils import Vector
from sculpt import smooth, spline


def fair(sections, steps=3):
    """Interpolate dimensions and offsets along the station axis."""
    axis, *columns = zip(*sections)
    curves = [list(zip(axis, values)) for values in columns]
    for start, end in zip(sections, sections[1:]):
        for i in range(steps):
            t = start[0] + (end[0] - start[0]) * i / steps
            yield t, *(spline(curve, t) for curve in curves)
    yield sections[-1]


def legend(card, name, project, paths, width=0.64):
    """Silkscreen strokes in mm, projected onto the local key surface."""
    verts, faces = [], []
    for path in paths:
        for (x1, y1), (x2, y2) in zip(path, path[1:]):
            dx, dy = x2 - x1, y2 - y1
            r = width * 0.5 / (dx * dx + dy * dy) ** 0.5
            first = len(verts)
            for x, y, side in [(x1, y1, -1), (x2, y2, 1)]:
                for s in (-side, side):
                    verts.append(project(x + (side * dx - s * dy) * r, y + (side * dy + s * dx) * r))
            faces.append(tuple(range(first, first + 4)))
    # Keep one-sided markings facing the cabin in the USD preview.
    obj = card.mesh(name, verts, faces, card.m.mark, False)
    direction = Vector((-1, 0, 0)) if name.startswith("Selector") else Vector((0, 0, 1))
    for poly in obj.data.polygons:
        if poly.normal.dot(direction) < 0:
            poly.flip()
    obj.data.update()


def latch(card, u, z, section):
    # Outer lip rolls down into the hand cup. Keep a narrow land to the
    # front for the mirror selector (LHD) or the passenger blanking plate.
    card.face(
        "Escutcheon",
        u,
        z,
        0.087,
        0.038,
        [
            (0.028, 0.99),
            (0.05, 1),
            (0.054, 0.994),
            (0.056, 0.968),
            (0.0565, 0.944),
            (0.056, 0.918),
            (0.055, 0.90),
            (0.048, 0.865),
            (0.042, 0.82),
            (0.036, 0.737),
            (0.035, 0.47),
        ],
        card.m.satin,
        0.36,
        0.025,
    )
    card.face(
        "FingerCup",
        u + 0.015 / card.length,
        z,
        0.062,
        0.026,
        [
            (0.031, 1),
            (0.045, 1),
            (0.048, 0.974),
            (0.048, 0.934),
            (0.044, 0.878),
            (0.038, 0.80),
            (0.037, 0.7),
            (0.0365, 0.34),
        ],
        card.m.recess,
        0.48,
        0.025,
    )
    # Blade sections in mm: longitudinal position, depth, half-thickness,
    # lower and upper edges. A narrow bright edge sweeps into the rounded heel.
    blade = [
        (-37, 52, 1, -7, -4),
        (-36, 54, 3, -10, -2),
        (-33, 58, 4, -11, -1),
        (-24, 62, 4, -12, 0),
        (-7, 64, 4.2, -12, 0),
        (9, 64, 4.6, -11.8, 1),
        (18, 63, 5.1, -11, 3.8),
        (28, 61, 6.1, -10, 11.8),
        (36, 59, 7.2, -9.6, 15.5),
        (49, 54, 9, -9.8, 17),
        (56, 48, 9.3, -10, 17),
        (61, 42, 6, -9, 16),
        (63, 39, 2, -7, 14),
    ]
    rows = []
    for q, d, half, low, high in fair(blade):
        rows.append(
            [
                (
                    (d + half * x - 0.8 * y * y) * 0.001,
                    u + 0.001 * q / card.length,
                    z + 0.0005 * (low + high + y * (high - low)),
                )
                for x, y in section
            ]
        )
    card.loft("Release", rows, card.m.silver)
    card.pivot(0.042, u + 0.058 / card.length, z + 0.003)
    card.face(
        "Pivot",
        u + 0.058 / card.length,
        z + 0.003,
        0.010,
        0.017,
        [(0.033, 1), (0.045, 0.99), (0.048, 0.93)],
        card.m.satin,
    )
    center = u - 0.058 / card.length
    card.face(
        "SwitchPlinth",
        center,
        z,
        0.0178,
        0.025,
        [(0.032, 1), (0.05, 0.99), (0.052, 0.95), (0.0528, 0.90), (0.0528, 0.5)],
        card.m.satin,
        0.32,
    )
    if not card.driver:
        return
    card.face(
        "MirrorSocket",
        center,
        z,
        0.012,
        0.012,
        [(0.052, 1), (0.054, 1), (0.0543, 0.96), (0.0535, 0.72)],
        card.m.recess,
        1,
    )
    # Fluted head above a narrow stem, with a lightly dished end cap.
    rows = []
    for d, rad, ribs in [
        (52, 6, 0),
        (59, 6, 0),
        (62, 8, 0),
        (63, 9, 0.25),
        (69, 9, 0.25),
        (70, 8.5, 0),
        (70.4, 7, 0),
        (70, 4, 0),
    ]:
        row = []
        for i in range(80):
            a = tau * i / 80
            radius = (rad + ribs * (-1) ** i) * 0.001
            row.append((d * 0.001, center + radius * cos(a) / card.length, z + radius * sin(a)))
        rows.append(row)
    card.loft("MirrorSelector", rows, card.m.vinyl)
    legend(
        card,
        "SelectorIndex",
        lambda x, y: (0.0705, center - 0.001 * x / card.length, z + 0.001 * y),
        [[(0, 4), (0, 7)]],
        1.2,
    )
    card.pivot(0.054, center, z, 1)
    legend(
        card,
        "SelectorLegend",
        lambda x, y: (0.05297, center - 0.001 * x / card.length, z + 0.001 * y),
        [
            [(-12, 14), (-12, 10), (-9.5, 10)],
            [(9.5, 10), (9.5, 14), (11.5, 14), (12.3, 13.4), (12.3, 12.6), (11.5, 12), (9.5, 12)],
            [(10.5, 12), (12.4, 10)],
            [(-1, 15), (-1, 18), (0, 18.5), (1, 18), (1, 15), (0, 14.5), (-1, 15)],
        ],
        0.52,
    )


WINDOW = [(-5, -3), (-3, 2), (4, 2), (5, -3), (-5, -3)]
LOCK = [(-3, -3), (-3, 1), (3, 1), (3, -3), (-3, -3)]


def switches(card, ring):
    d = 0.096
    u = 0.437 if card.driver else (0.203 if card.rear else 0.413)
    z = 0.618
    extent = (0.032, 0.074) if card.driver else (0.020, 0.028)
    if card.driver and card.three:
        extent = (0.032, 0.046)
    card.horizontal(
        "SwitchFrame",
        (d, u, z),
        extent,
        [
            (-0.016, 0.9),
            (-0.009, 1),
            (-0.003, 1),
            (-0.001, 0.97),
            (0, 0.93),
            (0, 0.85),
            (-0.001, 0.81),
            (-0.001, 0.35),
        ],
        card.m.satin,
    )
    rows = [12] if card.driver and card.three else ([-15, 40] if card.driver else [0])
    columns = [-14, 14] if card.driver else [0]
    for j, dv in enumerate(rows):
        for i, dd in enumerate(columns):
            key = "Rocker" + str(2 * j + i + 1)
            x, y = d + 0.001 * dd, u + 0.001 * dv / card.length
            card.horizontal(
                key + "Socket",
                (x, y, z),
                (0.0138, 0.020),
                [(-0.003, 1), (-0.0008, 0.98), (0.0002, 0.915), (0.0002, 0.54)],
                card.m.recess,
            )
            # Concave paddle rolling up into a nail lip with a shadow underneath.
            profile = [
                (-15, 0.4, 0.6),
                (-14, 1.9, 0.94),
                (-11, 2.4, 1),
                (1, 2.4, 1),
                (6, 2.9, 1),
                (9, 5, 1),
                (12, 7, 0.99),
                (14, 7, 0.95),
                (15, 5.6, 0.89),
            ]
            paddle = []
            for q, h, f in fair(profile, 2):
                paddle.append(
                    [
                        (
                            x + 0.0114 * a * f,
                            y + 0.001 * q / card.length,
                            z + 0.0005 * ((h - 1) + (h + 1) * b) - 0.0004 * a * a,
                        )
                        for a, b in ring
                    ]
                )
            card.loft(key, paddle, card.m.satin)
            legend(
                card,
                key + "Legend",
                lambda a, b: (x + a * 0.001, y + (-0.001 * b - 0.005) / card.length, z + 0.00266),
                [WINDOW, [(-5, -4.8), (5, -4.8)]],
                0.76,
            )
            card.pivot(x, y, z, 1)
    if not card.driver:
        return
    for side in (-1, 1):
        key = "LockButton" if side < 0 else "UnlockButton"
        x, y = d + side * 0.013, u - (0.024 if card.three else 0.051) / card.length
        card.horizontal(
            key,
            (x, y, z),
            (0.012, 0.0095),
            [(-0.003, 1), (0.0009, 1), (0.002, 0.93), (0.0022, 0.79)],
            card.m.vinyl,
        )
        shackle = [(-1.7, 1), (-1.7, 2.8), (-1, 3.6), (1, 3.6), (1.7, 2.8), (1.7, 1 if side < 0 else 2.4)]
        legend(
            card,
            key + "Legend",
            lambda a, b: (x + a * 0.001, y - b * 0.001 / card.length, z + 0.0023),
            [LOCK, shackle, [(0, -1.7), (0, -0.6)]],
            0.62,
        )
        card.pivot(x, y, z, 1)
    if card.three:
        return
    y = u + 0.012 / card.length
    card.horizontal(
        "WindowLock",
        (d, y, z),
        (0.024, 0.0067),
        [(-0.002, 1), (0.001, 1), (0.002, 0.91), (0.0022, 0.76)],
        card.m.vinyl,
    )
    legend(
        card,
        "WindowLockLegend",
        lambda a, b: (d + 0.001 * a, y - 0.001 * b / card.length, z + 0.0023),
        [WINDOW, [(-4, -4), (4, 3.5)]],
        0.74,
    )
    card.horizontal(
        "LockLamp", (d + 0.014, y, z), (0.0024, 0.0008), [(0.002, 1), (0.00235, 0.94)], card.m.red
    )
    card.pivot(d, y, z, 2)


def pull(card, section):
    """Sweep both the passenger pull and its inlay along a common curved spine."""
    root = card.pull_root
    # Distance along spine, inward, aft, height, thickness and width radii in mm.
    stations = [
        (0, 49, -2, 684, 23, 23),
        (16, 65, -2, 684, 22, 22),
        (26, 75, 0, 683, 19, 21),
        (36, 84, 5, 682, 17, 20),
        (46, 91, 11, 678, 15, 19),
        (55, 95, 17, 673, 14, 18.5),
        (71, 101, 28, 663, 14, 18),
        (110, 116, 55, 639, 14, 17),
        (145, 130, 81, 620, 15, 17.6),
        (163, 134, 96, 610, 16, 18.5),
        (174, 135, 106, 605, 16, 19),
        (187, 135, 118, 601, 16, 19),
        (203, 131, 134, 598, 16, 18),
        (221, 119, 147, 595, 17, 17),
        (241, 100, 152, 591, 18, 18),
    ]
    curve = list(fair(stations, 4))
    centers = [Vector((d, y, z)) for q, d, y, z, w, h in curve]
    rows, inlay = [], []
    # A true normal plane keeps the heel round as the pull returns to the door.
    up = Vector((0, 0.63, 0.78))
    for k, (q, _, _, _, w, h) in enumerate(curve):
        tangent = centers[min(k + 1, len(curve) - 1)] - centers[max(0, k - 1)]
        out = tangent.cross(up).normalized()
        lateral = out.cross(tangent).normalized()

        def point(a, b):
            d, y, z = centers[k] + out * a + lateral * b
            return 0.001 * d, root + 0.001 * y / card.length, 0.001 * z

        rows.append([point(w * x, h * y) for x, y in section])
        if 41 <= q <= 184:
            factor = min(smooth(39, 53, q), smooth(186, 170, q)) ** 0.45
            inlay.append([point(w - 0.22 + 2.35 * x, h * 0.676 * y * factor) for x, y in section])
    card.loft("Pull", rows, card.m.satin)
    card.loft("WoodPull", inlay, card.m.wood)
