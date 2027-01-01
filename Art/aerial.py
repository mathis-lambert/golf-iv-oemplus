"""Roof aerial. Common mounting shoe, 410 × 16 mm OE whip and optional short stub."""

from math import sin, cos, radians, tau
from mathutils import Vector
from coachwork import surface, oval

# Installed millimetres. Shaft lengths are measured along its axis, before compensating
# for the unapplied body transform shared with parts in components.py.
ANGLE = radians(33)
NORMAL = Vector((0, sin(ANGLE), cos(ANGLE)))
SIDE = Vector((1, 0, 0))
FORE = NORMAL.cross(SIDE)
FOOT = Vector((0, 1132, 1418.7))
SOCKET = FOOT + Vector((0, 18, 40))


def body(p):
    return p.x / 1.029, p.y, (p.z - 48) / 1.03


def section(center, major, minor, tilt, egg=0):
    direction = Vector((0, cos(tilt), -sin(tilt)))
    return [body(center + major * u * (1 + egg * v) * SIDE + minor * v * direction) for u, v in oval(48, 1)]


def base(rubber, polymer):
    # The five-door stamping is 6.1 mm lower at the hole and has a shallower slope.
    # Bury the lower skirt in both skins, keeping the upper bead clear of either.
    seal = [
        section(FOOT + Vector((0, 0, h)), w, d, radians(tilt), 0.075)
        for h, w, d, tilt in (
            (-8, 22, 34, 1.8),
            (-7.3, 22.8, 34.9, 1.8),
            (-6.3, 22.9, 34.8, 1.8),
            (-1.6, 22.5, 34.4, 3.2),
            (0.3, 22.1, 34, 3.55),
            (1.2, 21.8, 33.7, 3.55),
            (1.85, 21.3, 33.2, 3.55),
            (2, 20.8, 32.7, 3.55),
            (2.05, 19.1, 31, 3.55),
            (1.9, 18.8, 30.7, 3.55),
            (1.35, 18.6, 30.5, 3.55),
            (0.8, 18.4, 30.3, 3.55),
        )
    ]
    # A canted frustum. Its section normals approach the socket axis continuously.
    housing = [
        section(FOOT + Vector((0, y, z)), w, d, radians(tilt), egg)
        for y, z, w, d, tilt, egg in (
            (0, 0.4, 18.45, 30.3, 3.55, 0.075),
            (0, 1.5, 18.5, 30.4, 3.55, 0.075),
            (0.35, 2.7, 18.25, 29.9, 4.4, 0.07),
            (1, 4.3, 17.86, 28.9, 5.6, 0.062),
            (2.5, 7.8, 17.05, 26.8, 8.5, 0.049),
            (6, 15.2, 15.25, 22.6, 14.4, 0.034),
            (9.5, 22.4, 13.55, 18.45, 20, 0.022),
            (13, 29.5, 11.86, 14.25, 26, 0.012),
            (15.8, 35.6, 10.43, 10.95, 30.5, 0.006),
            (17, 38, 9.87, 9.92, 32, 0),
            (17.7, 39.4, 9.42, 9.43, 33, 0),
            (18, 40, 9.08, 9.08, 33, 0),
            (18.1, 40.16, 8.5, 8.5, 33, 0),
        )
    ]
    return [
        surface("Aerial_Gasket", seal, rubber, wrap=True, cap=True),
        surface("Aerial_Foot", housing, polymer, wrap=True, cap=True),
    ]


def shaft(label, profile, mat, segments=32):
    rows = [
        [body(SOCKET + h * NORMAL + (u * SIDE + v * FORE) * radius) for u, v in oval(segments, 1)]
        for h, radius in profile
    ]
    return surface(label, rows, mat, wrap=True, cap=True)


def helix(mat):
    rows = []
    for i in range(209):
        t = i / 208
        angle = 13 * t * tau
        spoke = SIDE * cos(angle) + FORE * sin(angle)
        h = 122 + 249 * t
        # Both ends of the spiral taper back inside the rubber jacket.
        r = 2.06 - 0.30 * t - max(0, 1 - min(t, 1 - t) * 55) * 0.65
        rows.append([body(SOCKET + (h + v * 0.49) * NORMAL + (r + u * 0.49) * spoke) for u, v in oval(7, 1)])
    return surface("AerialLong_Helix", rows, mat, wrap=True, cap=True)


def material(source, name, colour, roughness):
    # Keep trim and grille finishes untouched.
    mat = source.copy()
    mat.name = name
    p = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    p.inputs["Base Color"].default_value = (*colour, 1)
    p.inputs["Roughness"].default_value = roughness
    p.inputs["Metallic"].default_value = 0
    return mat


def build(parts, rubber, metal):
    plastic = material(metal, "AerialABS", (0.008, 0.009, 0.010), 0.49)
    seal = material(rubber, "AerialEPDM", (0.006, 0.0065, 0.007), 0.63)
    jacket = material(rubber, "AerialJacket", (0.009, 0.010, 0.012), 0.56)
    parts.extend(base(seal, plastic))
    # The nominal 410 mm long rod includes the hidden threaded end. Both rods
    # carry the same 5 mm stud, visible when the part is isolated.
    stud = [(-4, 2.1), (-3.6, 2.5), (2.65, 2.5), (2.74, 7.1)]
    parts.extend(
        [
            shaft(
                "Aerial_Socket",
                [
                    (-2, 8.6),
                    (0.2, 8.7),
                    (0.65, 8.62),
                    (1.5, 8.12),
                    (2, 7.65),
                    (2.15, 7.32),
                    (2.16, 6.7),
                    (2.55, 6.33),
                    (3.1, 6.2),
                ],
                plastic,
            ),
            shaft(
                "AerialLong_Boot",
                stud
                + [
                    (2.82, 7.36),
                    (3.15, 7.76),
                    (3.6, 7.95),
                    (4.5, 8),
                    (8, 7.82),
                    (16, 6.9),
                    (28, 5.9),
                    (46, 5.28),
                    (83, 4.97),
                    (105, 4.74),
                    (111, 4.5),
                    (116, 3.92),
                    (119, 3.21),
                    (120, 2.78),
                    (120.15, 2.49),
                ],
                jacket,
            ),
            shaft(
                "AerialLong_Mast",
                [
                    (119.2, 2.18),
                    (122, 2.16),
                    (371, 1.87),
                    (373, 1.94),
                    (374, 2.4),
                    (375, 2.62),
                    (403.5, 2.58),
                    (404.6, 2.37),
                    (405.45, 1.8),
                    (405.9, 1.1),
                    (406, 0.4),
                ],
                jacket,
                16,
            ),
            helix(jacket),
            shaft(
                "AerialShort_Stub",
                stud
                + [
                    (2.82, 7.36),
                    (3.15, 7.76),
                    (3.8, 8),
                    (6, 7.9),
                    (20, 6.72),
                    (52, 5.5),
                    (84, 4.5),
                    (91, 4.23),
                    (93, 3.76),
                    (94.4, 2.7),
                    (95, 1.6),
                    (95.2, 0.65),
                ],
                jacket,
            ),
        ]
    )
