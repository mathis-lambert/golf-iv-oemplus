"""Smoked ECE hatchback tail lamps, measured around the rear-quarter return."""

from math import cos, sin, tau

from optic_mesh import Geometry, Unit, cubic

# Five courses along the shell, from inner jamb to quarter panel. The upper course
# rolls off towards the tailgate. Local y is inverted on instantiation.
_COURSES = (
    (
        (483, 1945, 711),
        (512, 1952, 711),
        (545, 1949, 711),
        (586, 1941, 711),
        (628, 1927, 711),
        (667, 1907, 711),
        (701, 1883, 711),
        (731, 1855, 711),
        (756, 1821, 711),
        (773, 1777, 711),
        (783, 1728, 711),
        (786, 1679, 711),
        (777, 1626, 711),
    ),
    (
        (487, 1952, 776),
        (516, 1951, 776),
        (547, 1947, 776),
        (582, 1939, 776),
        (620, 1926, 776),
        (655, 1907, 776),
        (689, 1885, 776),
        (718, 1861, 776),
        (739, 1830, 776),
        (755, 1791, 776),
        (765, 1747, 776),
        (769, 1705, 776),
        (767, 1670, 776),
    ),
    (
        (492, 1947, 839),
        (523, 1945, 839),
        (555, 1940, 839),
        (585, 1933, 839),
        (613, 1921, 839),
        (644, 1903, 839),
        (675, 1883, 839),
        (701, 1861, 839),
        (722, 1835, 839),
        (737, 1800, 839),
        (747, 1762, 839),
        (750, 1728, 839),
        (749, 1700, 839),
    ),
    (
        (495, 1940, 895),
        (524, 1937, 895),
        (554, 1931, 895),
        (581, 1924, 895),
        (607, 1913, 895),
        (635, 1896, 895),
        (664, 1876, 895),
        (688, 1855, 895),
        (707, 1831, 895),
        (722, 1801, 895),
        (731, 1769, 895),
        (735, 1741, 896),
        (735, 1718, 895),
    ),
    (
        (535, 1917, 951),
        (560, 1908, 957),
        (580, 1901, 958),
        (599, 1892, 958),
        (622, 1877, 958),
        (647, 1858, 958),
        (668, 1837, 958),
        (685, 1815, 958),
        (697, 1791, 958),
        (706, 1767, 958),
        (710, 1752, 958),
        (712, 1743, 958),
        (715, 1724, 956),
    ),
)


def _point(u, v, inset):
    course = [cubic(row, u) for row in _COURSES]
    x, y, z = cubic(course, v)
    if v > 3 and u < 2:
        # Rounded upper inboard corner and convex face of the glass.
        x -= 9.2 * (1 - (2 * v - 7) ** 2) * (1 - u / 2) ** 2
    if 0 < v < 1 and u < 0.8:
        y += 6 * (1 - v) ** 3 * (1 - u / 0.8) ** 2
    angle = max(0, min(1, (u - 0.5) / 10)) * tau / 4
    return (x - inset * sin(angle), -y + inset * cos(angle), z)


def _patch(unit, name, bounds, cols, rows, prism, tint, radius, ridge):
    """Prismatic diffuser behind an independent polished outer surface."""
    u0, u1, v0, v1 = bounds

    def point(a, b, d):
        corner = max(0, 1 - min(b, 1 - b) / radius)
        u = u0 + (u1 - u0) * a + (0.048 * corner * corner) * (1 - 2 * a)
        v = v0 + (v1 - v0) * b
        return _point(u, v, d)

    glass = Geometry()
    glass.grid(56, 16, lambda i, j: point(i / 56, j / 16, 0), smooth=True)
    unit.add(name + "Cover", glass, tint)
    teeth = Geometry()

    def tooth(i, j):
        # The small positive facets are part of the coloured inner lens, not a decal.
        relief = ridge * (j % 2) + 0.28 * (i % 2) + 0.12 * ((j + i) % 2)
        return point(i / (cols * 2), j / (rows * 2), 2.7 + relief)

    teeth.grid(cols * 2, rows * 2, tooth)
    if name in ("Reverse", "Low", "Indicator", "Running"):
        # Continuous lenticular ridges in front of the microprisms.
        for k in range(rows):
            def lens(i, j):
                depth = (2.49, 1.94, 1.72, 1.94, 2.49)[j]
                return point(i / 48, (k + (j + 0.1) / 4.2) / rows, depth)
            teeth.grid(48, 4, lens, smooth=True)
    unit.add(name + "PrismCover", teeth, prism)


def _cavity(unit, name, bounds, mat, diameter=25, *, passive=False):
    """Four courses of scalloped metallised bowls. Adjacent walls meet at the ribs."""
    u0, u1, v0, v1 = bounds
    u, v = (u0 + u1) / 2, (v0 + v1) / 2
    origin = _point(u, v, 0)
    # A bulb carrier is nearly flat even though the lens wraps onto the wing.
    x, y, z = _point(u, v, 52)
    y = max(y, origin[1] + 42)
    bowl = Geometry()

    def cup(i, j):
        a, b = i / 24, j / 10
        weight = (4 * a * (1 - a)) * (4 * b * (1 - b))
        extra = 8 * weight if passive else 0
        px, py, pz = _point(u0 + (u1 - u0) * a, v0 + (v1 - v0) * b, 5.8 + extra)
        if passive:
            return px - 0.64 * (j % 2), py + 0.44 * (i % 2), pz
        d = weight * (y - py)
        return px + (x - origin[0]) * weight, py + d + 0.48 * (i % 2), pz

    bowl.grid(24, 10, cup)
    unit.add(name, bowl, mat)
    if not passive:
        unit.bulb(name, x, y, z, diameter / 2, 31 if diameter > 20 else 23, amber=name == "RearIndicator")


def _housing(unit):
    frame = Geometry()

    def wall(i, j):
        side = i // 48
        u = i / 48 - side
        a, b = ((12 * u, 0), (12, 4 * u), (12 * (1 - u), 4), (0, 4 * (1 - u)))[side]
        x, y, z = _point(a, b, 0)
        # Extend the rim on the outside of each bowl right up to the carrier.
        # Shrinking the return behind the top course cuts through the reflector.
        shrink, drop = (
            (0.991, 0.9),
            (1.012, 1.9),
            (1.018, 4),
            (1.022, 9),
            (1.022, 14),
            (1.019, 26),
            (1.016, 86),
        )[j]
        u = a / 12
        return 600 + (x - 600) * shrink - 0.58 * u * drop, y + drop * (1 - 0.64 * u), 836 + (z - 836) * shrink

    frame.grid(192, 6, wall, smooth=True, loop=True)

    def back(i, j):
        u = i / 48
        x, y, z = _point(i / 4, j / 4, 0)
        return 600 + (x - 600) * 1.016 - 0.58 * u * 86, y + 86 * (1 - 0.64 * u), 836 + (z - 836) * 1.016

    frame.grid(48, 16, back, smooth=True)
    unit.add("Housing", frame, unit.m.rubber)
    edging = Geometry()
    for v in (0, 1, 2, 3, 4):

        def rib(i, j):
            x, y, z = _point(i / 5, v, (3, 1.7, 0.1, 0.05, 1, 4, 10)[j])
            return x, y, z + (-2.2, -1.7, -1.2, 0.25, 1.3, 1.85, 2)[j]

        edging.grid(60, 6, rib, smooth=True)
    for u, v0, v1 in ((0.09, 0, 4), (2.92, 0, 1), (11.93, 0, 4)):
        edging.grid(
            4,
            24,
            lambda i, j: _point(u + (i - 2) * 0.037, v0 + (v1 - v0) * j / 24, (5, 1.1, 0.3, 1, 5)[i]),
            smooth=True,
        )
    unit.add("Lip", edging, unit.m.edge)


def tail(side, m):
    unit = Unit("OpticBack" + ("L" if side > 0 else "R"), side, m, rear=True)
    _housing(unit)
    # Hatchback N94-0058 lamp carrier. As photographed on this car: smoked centre,
    # lower inboard clear reversing panel, lower outer reflector in both moulds.
    _patch(unit, "Stop", (0.08, 11.98, 3, 4), 92, 9, m.ruby_prism, m.red, 0.13, 1.15)
    _patch(unit, "Indicator", (0.09, 11.95, 2, 3), 103, 9, m.smoke_prism, m.smoke, 0.11, 0.62)
    _patch(unit, "Running", (0.09, 11.95, 1, 2), 108, 9, m.smoke_prism, m.smoke, 0.11, 0.56)
    _patch(unit, "Reverse", (0.09, 2.91, 0.045, 0.95), 22, 10, m.clear_prism, m.glass, 0.13, 0.8)
    _patch(unit, "Low", (2.93, 11.95, 0.025, 1), 78, 10, m.ruby_prism, m.red, 0.12, 1.35)
    _cavity(unit, "Brake", (0.05, 7.28, 3, 4), m.ruby)
    _cavity(unit, "RearIndicator", (0.05, 7.40, 2, 3), m.turn)
    _cavity(unit, "Tail", (0.05, 7.23, 1, 2), m.ruby, 19)
    _cavity(unit, "Reverse", (0.05, 2.92, 0, 1), m.silver)
    _cavity(unit, "RearFog" if side > 0 else "Blank", (2.92, 6.8, 0, 1), m.ruby, passive=side < 0)
    for i, (start, mat) in enumerate(((6.8, m.ruby), (7.23, m.ruby), (7.4, m.turn), (7.28, m.ruby))):
        _cavity(unit, "Side" + str(i), (start, 11.96, i, i + 1), mat, passive=True)
    return unit.complete()


def third_stop(m):
    """Curved LED carrier inside the rear glass. One circuit drives the entire strip."""
    unit = Unit("OpticCentre", 1, m, rear=True)

    def bend(x, d, z):
        return x, -1636 + x * x * 0.00025 + d + z * 0.91, 1336 + z

    frame = Geometry()
    section = (
        (-1, -9),
        (-0.3, -10.5),
        (1, -11.2),
        (25, -11.2),
        (30, -10),
        (34, -7),
        (44, 3),
        (46, 7),
        (46, 19),
        (44, 21),
        (32, 21),
        (10, 13),
        (2, 12),
        (-0.6, 11),
        (-1, 9),
        (3, 8.5),
        (12, 8.5),
        (12, -8.5),
        (3, -8.5),
        (-1, -9),
    )
    frame.grid(20, len(section) - 1, lambda i, j: bend((i - 10) * 14.8, *section[j]), smooth=True)
    for s in (-1, 1):
        cap = []
        for d, z in section[:-1]:
            cap.append(len(frame.vertices))
            frame.vertices.append(bend(s * 148, d, z))
        frame.faces.append(tuple(cap if s < 0 else cap[::-1]))
        frame.smooth.append(False)
    unit.add("Housing", frame, m.rubber)
    carrier, diodes, glass = Geometry(), Geometry(), Geometry()
    for i in range(32):
        x = (i - 15.5) * 8.85
        carrier.grid(
            4,
            6,
            lambda j, k: bend(
                x + 2.2 * (j - 2),
                4.4 + 6 * (1 - ((j - 2) / 2) ** 2) * (1 - ((k - 3) / 3) ** 2),
                2.75 * (k - 3),
            ),
        )
        diodes.lathe(
            [(0.05, 2.5), (1.6, 2.8), (2.6, 4), (3, 5.7), (3, 10)],
            lambda r, d, a: bend(x + r * cos(a), d, r * sin(a)),
            16,
        )
    glass.grid(
        56, 6, lambda i, j: bend((i - 28) * 5.11, 0.25 + 0.3 * ((j - 3) / 3) ** 2, (j - 3) * 2.8), smooth=True
    )
    unit.add("Brake", carrier, m.ruby)
    unit.add("Brake_Bulb", diodes, m.ruby)
    unit.add("Cover", glass, m.red)
    return unit.complete()
