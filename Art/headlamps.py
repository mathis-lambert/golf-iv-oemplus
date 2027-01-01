"""Golf IV clear-lens halogen headlamp with optional H3 and a fender repeater."""

from math import cos, sin, sqrt, tau

from mathutils import Vector
from mathutils.geometry import delaunay_2d_cdt

from optic_mesh import Geometry, Unit, cubic

# Perimeter of the existing clear glass at its return onto the mounting flange.
_RIM = (
    (717.8, 675),
    (716.6, 686.7),
    (713.6, 698.8),
    (708.8, 711.7),
    (700.2, 725.4),
    (683.1, 738.4),
    (650.8, 744.8),
    (613.8, 745.1),
    (579.7, 742.4),
    (550, 738.9),
    (499, 731.1),
    (451.8, 721.8),
    (428.2, 715.9),
    (406.4, 708.2),
    (395.7, 697.5),
    (390, 675),
    (388.9, 663.6),
    (390.4, 651.8),
    (393.3, 638.8),
    (400.2, 624.7),
    (419.9, 613),
    (454.5, 608.8),
    (489.2, 608.2),
    (550, 608.2),
    (611, 608),
    (645.8, 608.7),
    (680.6, 612.7),
    (701.9, 624),
    (711.3, 637.7),
    (716, 650.8),
)
# Centre x/z, aperture radius, dish depth, capsule radius and length in mm.
# VW SSP 200/087. The H7 carries the anti-glare shield on two upper stays.
_BEAMS = {
    "Main": (455, 666, 46, 61, 4.5, 33),
    "Dipped": (641, 678, 54, 73, 5.9, 38),
    "FrontIndicator": (546, 702, 23, 45, 11.6, 31),
    "Fog": (546, 645, 22, 47, 5.5, 27),
    "Position": (510, 655, 8, 19, 4.9, 17),
}


def _depth(x, z):
    # Quartic fit to ray intersections through the curved glazing (0.5 mm RMS).
    u, v = (x - 550) / 100, (z - 675) / 100
    return (
        -1969.92
        + u * (23.15 + u * (4.48 + u * (0.52 + u * 1.63)))
        + v
        * (
            24.94
            + u * (1.50 + u * (2.065 + u * 0.98))
            + v * (9.17 + u * (-3.71 + u * 9.73) + v * (13.6 + u * (-13.14) + v * 39.46))
        )
    )


def _rim(i, inset):
    x, z = cubic((_RIM[-1],) + _RIM + _RIM[:2], 1 + i / 3)
    return 550 + (x - 550) * (1 - inset / 165), 675 + (z - 675) * (1 - inset / 66)


def _cover(unit):
    """Two polished faces and a rolled edge that seats against the black gasket."""
    lens = Geometry()
    n = 3 * len(_RIM)
    # The outer loop is the flange survey, the independent inner and outer
    # grids follow the same optical curvature. Inset the edge by a fraction
    # of a millimetre where it rolls onto the return.
    bands = [(0.95 * i / 21, 0) for i in range(1, 22)]
    bands += [(0.985, 0.05), (0.993, 0.23), (0.998, 0.71), (1, 1.5),
              (1, 4.65), (0.998, 5.2), (0.988, 5.38), (0.981, 4.9),
              (0.978, 3.9), (0.973, 3.45)]
    bands += [(0.95 * i / 21, 3.3) for i in range(21, 0, -1)]

    def point(i, j):
        r, inset = bands[j]
        px, pz = _rim(i, 0)
        x, z = 550 + (px - 550) * r, 675 + (pz - 675) * r
        return x, _depth(x, z) + inset, z

    lens.grid(n, len(bands) - 1, point, loop=True, smooth=True)
    # Around +Y the outside is wound towards the front of the vehicle.
    lens.faces = [tuple(reversed(f)) for f in lens.faces]
    last = (len(bands) - 1) * n
    for start, depth in ((0, 0), (last, 3.3)):
        centre = len(lens.vertices)
        lens.vertices.append((550, _depth(550, 675) + depth, 675))
        for i in range(n):
            triangle = (centre, start + i, start + (i + 1) % n)
            lens.faces.append(triangle if start == 0 else triangle[::-1])
            lens.smooth.append(True)
    unit.add("Cover", lens, unit.m.clear)


def _case(unit):
    """The back moulding, raised mounting channel and two removable dust caps."""
    shell = Geometry()
    profile = ((1, 8), (0, 15), (-1, 36), (0, 65), (3, 83), (8, 102), (15, 116), (19, 122), (44, 126), (65, 126))

    def point(i, j):
        inset, d = profile[j]
        x, z = _rim(i, inset)
        return x, _depth(x, z) + d + 9 * max(0, j - 4), z

    shell.grid(3 * len(_RIM), len(profile) - 1, point, loop=True, smooth=True)
    for name in ("Main", "Dipped"):
        x, z, r, *_ = _BEAMS[name]
        shell.spindle(x, _depth(x, z) + 146, z, [(r, -23), (r + 1, -3), (r - 1, 4), (r, 6), (r, 10),
                         (r - 2, 12), (r - 9, 12), (r - 10, 15), (r - 18, 15), (r - 19, 12), (0.01, 12)], 48)
    unit.add("RearCase", shell, unit.m.rubber)


def _trim(unit):
    mask = Geometry()
    seal = Geometry()
    for target, profile in (
        (seal, [(-0.75, 12), (0.25, 6), (1.4, 4.9), (2.9, 6.1), (4.5, 11), (4.5, 52)]),
        (
            mask,
            [
                (2.1, 11),
                (3.3, 8.7),
                (4.3, 8.5),
                (5.4, 9.1),
                (5.9, 11),
                (5.95, 14),
                (7.4, 15),
                (9.1, 17),
                (10.4, 21),
                (10.8, 30),
                (11.4, 44),
                (12, 55),
                (13, 69),
            ],
        ),
    ):

        def strip(i, j):
            inset, d = profile[j]
            x, z = _rim(i, inset)
            return x, _depth(x, z) + d, z

        target.grid(3 * len(_RIM), len(profile) - 1, strip, loop=True, smooth=True)
    unit.add("Gasket", seal, unit.m.rubber)
    # Continuous chromed mask with five pierced openings. No faces over the lamps.
    points, loops = [], []

    def boundary(coords):
        start = len(points)
        points.extend(Vector(p) for p in coords)
        loops.append(list(range(start, len(points))))

    boundary(_rim(i, 8) for i in range(3 * len(_RIM)))
    for x, z, r, *_ in _BEAMS.values():
        boundary((x + (r + 1) * cos(tau * i / 64), z + (r + 1) * sin(tau * i / 64)) for i in range(64))
    for z in range(616, 737, 9):
        for x in range(399, 710, 10):
            points.append(Vector((x, z)))
    vertices, _, faces, _, _, sources = delaunay_2d_cdt(points, [], loops, 1, 0.0001)
    start = len(mask.vertices)
    for x, z in vertices:
        distance = min(sqrt((x - cx) ** 2 + (z - cz) ** 2) - r for cx, cz, r, *_ in _BEAMS.values())
        y = _depth(x, z) + 56 + min(10, distance * 0.24) - 0.055 * (z - 670)
        mask.vertices.append((x, y, z))
    for face, orig in zip(faces, sources):
        if orig == [0]:
            mask.faces.append(tuple(k + start for k in face))
            mask.smooth.append(True)
    unit.add("HousingChrome", mask, unit.m.polished)
    # Serrated reflector at the upper and lower margins of the enclosure.
    lip = Geometry()
    for a, b in ((2, 14), (20, 26)):

        def flutes(i, j):
            x, z = _rim((a + (b - a) * i / 144) * 3, (5.1, 5.8, 6.8, 7.4, 8.2, 8.65)[j])
            return x, _depth(x, z) + 11 + 1.9 * j + 0.65 * (i % 2), z

        lip.grid(144, 5, flutes)
    unit.add("Ribbing", lip, unit.m.silver)
    # Folded shelf under both bowls. Its middle rises to the lip of the H3.
    shelf = Geometry()

    def ledge(i, j):
        x, z = (
            (426, 617),
            (442, 615),
            (466, 614),
            (486, 616),
            (513, 617),
            (546, 615),
            (573, 617),
            (601, 618),
            (625, 617),
            (643, 617),
            (666, 619),
            (680, 623),
        )[i]
        dy, dz = [(39, -1), (27, -0.8), (20, 0), (14, 1.3), (13, 1.8), (14, 2.4), (21, 3), (29, 4), (43, 7)][
            j
        ]
        return x, _depth(x, z) + dy + 17, z + dz

    shelf.grid(11, 8, ledge, smooth=True)
    unit.add("LowerShelf", shelf, unit.m.polished)


def _bowl(unit, name, spec):
    x, z, r, depth, width, length = spec
    small = r < 30
    steps = 48 if small else 96
    # Recess the modules relative to the lens. Front mouths are less
    # raked than the cover, with the optical axis along the vehicle.
    d = _depth(x, z) + {"Dipped": 43, "Main": 50, "Fog": 44, "Position": 48, "FrontIndicator": 41}[name]

    def surface(radius, offset, a):
        u, h = x + radius * cos(a), z + radius * sin(a)
        return u, d + 0.42 * (_depth(u, h) - _depth(x, z)) * (radius / r) ** 2 + offset, h

    rim = Geometry()
    rim.lathe(
        [
            (r - 2, 4),
            (r - 1.6, 0.9),
            (r - 0.7, -0.1),
            (r + 0.2, -0.55),
            (r + 1.75, -0.48),
            (r + 2.55, 0.4),
            (r + 2.8, 1.4),
            (r + 3, 4),
            (r + 3, 11),
            (r + 3.4, 25),
            (r + 3.8, 38),
        ],
        surface,
        steps,
    )
    unit.add(name + "Bezel", rim, unit.m.polished)

    dish = Geometry()
    start = min(r * 0.52, width + 1.8)
    # Fresnel facets alternate vertically to break up the reflection of the bay.
    rows = 9 if small else 16

    def facet(i, j):
        radius = start + (r - 1.3 - start) * j / rows
        angle = tau * i / steps
        rib = 0.13 if small else 0.24
        step = rib * ((i % 6 == 2) + 0.47 * (j % 4 == 2))
        if not small:
            step += 0.7 * cos(6 * angle) * (radius / r) ** 0.7 + 0.38 * sin(angle * 6 + j * 0.4)
            if name == "Dipped":
                step += 2.4 * cos(4 * angle) * sin(tau * j / (2 * rows))
        return surface(radius, 2 + depth * (1 - (radius / r) ** 2) + step, angle)

    dish.grid(steps, rows, lambda i, j: facet(i, rows - j), loop=True)
    unit.add(name, dish, unit.m.silver)
    unit.bulb(name, x, d + depth, z, width, length, amber=name == "FrontIndicator")
    if not small:
        sleeve = Geometry()
        sleeve.spindle(
            x,
            d + depth,
            z,
            [
                (start - 0.5, 1),
                (start, -3),
                (start + 1, -4.2),
                (start + 2.5, -4.5),
                (start + 3, -2),
                (start + 4, 1),
            ],
            32,
        )
        unit.add(name + "Collar", sleeve, unit.m.satin)

    if name == "Dipped":
        shield = Geometry()
        shield.spindle(
            x,
            d,
            z,
            [
                (0.1, 9.5),
                (4, 10.1),
                (8, 11.6),
                (11, 15),
                (11.5, 17.5),
                (11.5, 20),
                (10.3, 20.5),
                (10, 16.6),
                (8, 14),
                (0.1, 11),
            ],
            48,
        )
        for side in (-1, 1):

            def stay(i, j):
                dx, dy = [
                    (0, 0),
                    (0.3, -0.4),
                    (3.1, -0.4),
                    (3.4, 0),
                    (3.4, 1.2),
                    (3.1, 1.6),
                    (0.3, 1.6),
                    (0, 1.2),
                ][i]
                return (x + side * (5 + 11 * j / 8 + dx), d + 16 + 3.0 * j + dy, z + 6 + j * 5.2)

            shield.grid(8, 8, stay, loop=True, smooth=True)
        unit.add("H7Cap", shield, unit.m.satin)
    elif name in ("FrontIndicator", "Fog"):
        # Curved vertically fluted insert, narrower rib pitch over the H3 projector.
        prism = Geometry()
        cols = 30 if name == "FrontIndicator" else 48

        def tooth(i, j):
            cx = 2 * i / cols - 1
            cz = 2 * j / 20 - 1
            u, h = cx * sqrt(1 - 0.5 * cz * cz), cz * sqrt(1 - 0.5 * cx * cx)
            sag = (1 - u * u - h * h) * (4 if name == "FrontIndicator" else 7)
            k = r - 2.1
            pitch = 1.26 if name == "FrontIndicator" else 0.71
            return (
                x + k * u,
                d + 4 + (_depth(x + k * u, z + k * h) - _depth(x, z)) - sag + pitch * (i % 2),
                z + k * h,
            )

        prism.grid(cols, 20, tooth)
        unit.add(name + "PrismCover", prism, unit.m.clear_prism)
        if name == "Fog":
            # Secondary convex condenser behind the fluted H3 glass.
            condenser = Geometry()
            condenser.lathe(
                [
                    (0.01, 5),
                    (0.16, 5.1),
                    (0.4, 5.6),
                    (0.6, 6.6),
                    (0.75, 7.9),
                    (0.9, 10),
                    (0.97, 12.5),
                    (1, 15),
                ],
                lambda radius, dy, a: surface(radius * (r - 3), dy, a),
                40,
            )
            unit.add("CondenserCover", condenser, unit.m.glass)


def headlight(side, m):
    unit = Unit("OpticFront" + ("L" if side > 0 else "R"), side, m)
    _cover(unit)
    _case(unit)
    _trim(unit)
    for name, spec in _BEAMS.items():
        _bowl(unit, name, spec)
    return unit.complete()


def repeater(side, m):
    """Small clear oval wing lens. Local X runs along the car and -Y points out."""
    unit = Unit("OpticFront" + ("L" if side > 0 else "R"), side, m, lateral=True)

    def shell(x, z, inset):
        return -879.8 + x, -814.2 + 0.028 * z + 0.0007 * x * x + 0.0014 * z * z + inset, 806.4 + z

    def oval(r, d, a):
        x, z = cos(a), sin(a)
        return shell(33.8 * r * x * (1 + 0.085 * z * z), 17.45 * r * z * (1 + 0.1 * x * x), d)

    cover = Geometry()
    cover.lathe(
        [
            (0.001, -1),
            (0.4, -1),
            (0.73, -0.8),
            (0.86, -0.3),
            (0.95, 0.55),
            (1, 2.1),
            (1.02, 4),
            (1.015, 6),
            (1, 7.5),
        ],
        oval,
        56,
    )
    unit.add("SideCover", cover, m.glass)
    seal = Geometry()
    seal.lathe([(0.96, 6.9), (1.012, 7.2), (1.029, 7.6), (1.03, 8.6), (1.015, 15), (0.93, 18)], oval, 56)
    unit.add("SideSeal", seal, m.rubber)
    dish = Geometry()
    dish.lathe(
        [(0.02, 13), (0.20, 13), (0.25, 10), (0.48, 8), (0.75, 5), (0.93, 4), (1, 2.7), (1, 8)],
        lambda r, d, a: oval(r * 0.965, d, a),
        44,
    )
    unit.add("Repeater", dish, m.silver)
    prism = Geometry()

    def ridges(i, j):
        u, v = i / 23 - 1, j / 9 - 1
        return shell(
            32.7 * u * sqrt(1 - 0.5 * v * v),
            16.7 * v * sqrt(1 - 0.5 * u * u),
            1.1 + 1.15 * (i % 2) + 0.6 * (j % 2) + 0.23 * ((i+j)%2),
        )

    prism.grid(46, 18, ridges)
    flange = Geometry()
    flange.lathe([(0.934, 4.7), (0.935, 2.45), (0.949, 2), (0.966, 2.2), (0.983, 3.0),
                  (0.986, 4.7), (0.995, 5), (1.006, 5.55), (1.004, 6.90)], oval, 72)
    unit.add("RepeaterLip", flange, m.polished)
    unit.add("RepeaterPrismCover", prism, m.clear_prism)
    unit.bulb("Repeater", -879.8, -794.6, 806.4, 4.7, 14, amber=True)
    return unit.complete()
