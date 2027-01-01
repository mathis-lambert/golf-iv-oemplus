"""Optional Golf IV seat-heater controls, figure B1J-118D, manual p. 43.

The left-hand wheel is common to both switches. Only the outside corner
radii change. Coordinates follow climate._point, with dimensions in mm.
"""

from math import cos, sin, tau

from mathutils import Vector, Matrix
from wheels import geometry


from switch_geometry import outline, sweep, stroke, face as position


def _housing(hand, point):
    # Injection-moulded flange and the 0.55 mm radius of its front edge.
    rows = []
    for inset, depth in [
        (0, -14),
        (0, -0.55),
        (0.04, -0.34),
        (0.16, -0.16),
        (0.34, -0.04),
        (0.55, 0),
        (0.86, 0),
    ]:
        path = outline(39.05 - 2 * inset, 25.25 - 2 * inset, 3.2 - inset, max(0.14, 0.6 - inset), hand)
        rows.append([point(u, depth, v) for u, v in path])
    # Wide, shallow finger dish terminating at a separate aperture for the drum.
    for w, h, r, x, bow, depth in [
        (26.1, 16.3, 1.8, 0, 0.98, 0),
        (25.7, 15.9, 1.7, 0, 0.98, -0.04),
        (25.1, 15.3, 1.55, 0, 0.95, -0.22),
        (24.4, 14.6, 1.52, 0, 0.9, -0.64),
        (23.7, 13.95, 1.36, 0, 0.83, -0.82),
        (23.1, 13.5, 1.31, 0, 0.8, -0.85),
        (11.8, 13.2, 1.28, -5.1, 0, -0.85),
        (11.3, 12.85, 1.1, -5.1, 0, -1),
        (10.95, 12.5, 0.9, -5.1, 0, -1.34),
        (10.95, 12.5, 0.9, -5.1, 0, -14),
    ]:
        path = outline(w, h, r, r, hand, x, bow)
        rows.append([point(u, depth, v) for u, v in path])
    return sweep(rows, True)


def _symbol(point):
    paths = [
        [
            (-4.4, -0.9),
            (1.2, -0.9),
            (2.6, 3.1),
            (3.1, 3.4),
            (3.65, 3.2),
            (3.85, 2.7),
            (1.9, -2.5),
            (-3.9, -2.5),
            (-4.4, -0.9),
        ]
    ]
    for x in (-3, -1.48, 0.04):
        paths.append([(x + 0.28 * sin(0.79 * j), -3.42 + j * 0.435) for j in range(14)])
    return stroke(paths, lambda u, v: point(u + 6.05, -0.8, v), 0.44)


def _drum(point):
    rows = []
    for i in range(-20, 21):
        u = i / 4
        row = []
        for j in range(144):
            a = tau * j / 144
            # Interrupted transverse serrations leave smooth lands for the numerals.
            bump = 0.17 if j % 4 in (1, 2) and (abs(i) > 10 or 6 < j % 24 < 18) else 0
            r = 11.6 + bump - 0.46 * (u / 5) ** 12
            row.append(point(u, a, r))
        rows.append(row)
    return sweep(rows, False)


def _numbers(point):
    zero = [(1.26 * sin(i * tau / 32), 1.9 * cos(i * tau / 32)) for i in range(33)]
    digits = [
        zero,
        [(-0.93, 0.98), (0.1, 1.87), (0.1, -1.9)],
        [
            (-1.28, 1.12),
            (-0.98, 1.71),
            (-0.26, 1.97),
            (0.55, 1.86),
            (1.03, 1.41),
            (1.06, 0.74),
            (0.73, 0.16),
            (-1.26, -1.83),
            (1.32, -1.83),
        ],
        [
            (-1.23, 1.48),
            (-0.53, 1.92),
            (0.42, 1.92),
            (1.06, 1.49),
            (1.07, 0.72),
            (0.48, 0.16),
            (-0.26, 0.07),
            (0.41, 0.03),
            (1.11, -0.39),
            (1.19, -1.16),
            (0.71, -1.74),
            (-0.08, -1.97),
            (-0.92, -1.8),
            (-1.28, -1.39),
        ],
        [(0.7, -1.95), (0.7, 1.97), (-1.46, -0.71), (1.37, -0.71)],
        [
            (1.11, 1.79),
            (-0.96, 1.79),
            (-1.14, 0.08),
            (-0.09, 0.49),
            (0.79, 0.32),
            (1.23, -0.27),
            (1.24, -1.06),
            (0.82, -1.71),
            (-0.13, -1.97),
            (-0.98, -1.72),
            (-1.21, -1.31),
        ],
    ]
    paths = [[(x, z - i * tau * 11.6 / 6) for x, z in digit] for i, digit in enumerate(digits)]
    return stroke(paths, lambda x, z: point(x, z / 11.6, 11.67), 0.49)


def build(stack):
    for hand, label in [(-1, "Left"), (1, "Right")]:

        def face(u, depth, v):
            return position(hand * 85 + u, depth, v)

        def add(name, mesh, material, origin):
            vertices, faces = mesh
            obj = geometry("Cabin_SeatHeat_" + label + name, [v - origin for v in vertices], faces, material)
            obj.location = origin
            obj.data.set_sharp_from_angle(angle=0.64)
            stack.parts.append(obj)
            return obj

        add("Housing", _housing(hand, face), stack.abs, face(0, 0, 0))
        add("Legend", _symbol(face), stack.white, face(0, 0, 0))
        axis = face(-5.1, -10, 0)

        def rotary(u, a, r):
            return axis + Vector((-u * 0.001, r * cos(a) * 0.001, r * sin(a) * 0.001))

        wheel = add("Wheel", _drum(rotary), stack.grip, axis)
        numbers = add("Numbers", _numbers(rotary), stack.white, axis)
        numbers.parent = wheel
        numbers.matrix_parent_inverse = Matrix.Translation(-axis)
