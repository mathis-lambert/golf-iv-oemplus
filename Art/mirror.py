"""Interior manual day/night mirror. Dimensions of sections in millimetres."""

from math import cos, sin, tau
from mathutils import Vector
from finishes import grain
from wheels import geometry

CENTRE = Vector((-0.044, -0.340, 1.198))
EYE = Vector((0.289, 0.790, 1.027))
REAR = Vector((-0.39, 1.736, 1.10))


def outline():
    # Long arcs blend into a larger upper corner and a short lower return.
    spans = [
        ((0, 34.4), (30, 34.4), (78, 33.2), (100, 31.9)),
        ((100, 31.9), (109, 31.37), (114.7, 27.7), (115.7, 19.4)),
        ((115.7, 19.4), (117.1, 7.78), (118.25, -11.8), (117.8, -21.5)),
        ((117.8, -21.5), (117.46, -28.8), (112.7, -32.8), (104.7, -33.1)),
        ((104.7, -33.1), (80, -34.03), (26, -34.2), (0, -34.2)),
    ]
    half = []
    for a, b, c, d in spans:
        for i in range(14):
            t = i / 14
            half.append(
                tuple(
                    (1 - t) ** 3 * p + 3 * t * (1 - t) ** 2 * q + 3 * t * t * (1 - t) * r + t**3 * s
                    for p, q, r, s in zip(a, b, c, d)
                )
            )
    return half + [(0, -34.2)] + [(-x, z) for x, z in reversed(half[1:])]


def build(material, box):
    parts = []
    cream = material("Mirror_PearlGrey", (0.39, 0.379, 0.35), 0, 0.46)
    stem = material("Mirror_Stem", (0.24, 0.236, 0.231), 0, 0.53)
    black = material("Mirror_Shadow", (0.014, 0.014, 0.015), 0, 0.54)
    glass = material("Cabin_MirrorGlass", (0.73, 0.755, 0.742), 1, 0.018)
    for m in [stem, cream]:
        shader = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
        grain(m, 1890, 0.23, 0.000075, shader.inputs["Normal"])

    # The normal bisects directions to the viewer and the rear window. No image texture.
    normal = ((EYE - CENTRE).normalized() + (REAR - CENTRE).normalized()).normalized()
    right = normal.cross(Vector((0, 0, 1))).normalized()
    up = right.cross(normal)

    def local(x, y, z):
        return CENTRE + 0.001 * (x * right + y * normal + z * up)

    pivot = local(0, -35, 7)

    def mesh(tag, rings, mat, origin=pivot, loop=False):
        n = len(rings[0])
        verts = [p - origin for row in rings for p in row]
        faces = []
        for i in range(len(rings) if loop else len(rings) - 1):
            a = i * n
            b = ((i + 1) % len(rings)) * n
            for j in range(n):
                k = (j + 1) % n
                faces.append((a + j, a + k, b + k, b + j))
        if not loop:
            faces += [tuple(reversed(range(n))), tuple(range(len(verts) - n, len(verts)))]
        obj = geometry("Cabin_Mirror" + tag, verts, faces, mat)
        if not loop:
            for poly in obj.data.polygons:
                if len(poly.vertices) > 4:
                    poly.use_smooth = False
        obj.location = origin
        parts.append(obj)

    contour = outline()

    def casing(tag, profile, mat, loop=False):
        rings = []
        for w, h, depth, crown in profile:
            rings.append(
                [
                    local(x * w, depth + crown * ((x / 118) ** 2 + 0.38 * (z / 34) ** 2), z * h)
                    for x, z in contour
                ]
            )
        mesh(tag, rings, mat, loop=loop)

    casing(
        "Shell",
        [
            (0.08, 0.14, -36.5, 0.1),
            (0.26, 0.32, -35.8, 1.3),
            (0.48, 0.53, -34.2, 3.8),
            (0.70, 0.74, -32, 7.7),
            (0.86, 0.86, -29.3, 9.3),
            (0.93, 0.924, -26.4, 8.7),
            (0.973, 0.957, -22.3, 7.2),
            (0.987, 0.974, -17.4, 4.7),
            (0.994, 0.992, -10.7, 2.1),
            (1, 1, -5.7, 0.4),
            (0.999, 0.998, -4.65, 0.15),
            (0.996, 0.986, -4.2, 0),
            (0.98, 0.94, -4.2, 0),
        ],
        cream,
    )
    casing(
        "PartingLine",
        [
            (0.989, 0.976, -4.5, 0),
            (0.996, 0.986, -4.15, 0),
            (0.996, 0.986, -3.69, 0),
            (0.989, 0.976, -3.45, 0),
        ],
        black,
    )
    casing(
        "Lip",
        [
            (0.984, 0.953, -3.65, 0),
            (0.998, 0.992, -3.65, 0),
            (1, 1, -3.3, 0),
            (1, 1, -1.7, 0),
            (0.998, 0.997, -0.35, 0),
            (0.993, 0.981, 1.1, 0),
            (0.987, 0.963, 1.85, 0),
            (0.979, 0.94, 2.1, 0),
            (0.972, 0.922, 2.04, 0),
            (0.964, 0.896, 1.71, 0),
            (0.960, 0.881, 0.82, 0),
            (0.958, 0.873, 0.12, 0),
            (0.958, 0.873, -2.46, 0),
        ],
        cream,
        True,
    )
    casing(
        "Seal",
        [
            (0.964, 0.88, -2.1, 0),
            (0.960, 0.877, 0.15, 0),
            (0.956, 0.865, 0.15, 0),
            (0.953, 0.857, -0.28, 0),
            (0.953, 0.857, -2.1, 0),
        ],
        black,
        True,
    )
    casing(
        "Glass",
        [
            (0.956, 0.863, -1.82, 0),
            (0.956, 0.863, -0.19, 0),
            (0.955, 0.859, -0.03, 0),
            (0.953, 0.856, 0, 0),
            (0.94, 0.83, 0, 0),
        ],
        glass,
    )
    # A flared, hand-operated tab is hinged under the glass.
    angles = [i * tau / 56 for i in range(56)]

    def squircle(v):
        return (abs(v) ** 0.49) * (1 if v >= 0 else -1)

    tab = [
        (-31, -16, 11, 5),
        (-35, -15, 11.8, 5.1),
        (-39, -12, 13, 6),
        (-42, -9, 15.2, 7.8),
        (-44.6, -7.2, 15.9, 8.8),
        (-46, -6.7, 15.7, 8.5),
        (-47, -6.5, 14.4, 7.5),
        (-47.5, -6.5, 12, 6),
    ]
    mesh(
        "Switch",
        [[local(w * squircle(cos(a)), d + h * squircle(sin(a)), z) for a in angles] for z, d, w, h in tab],
        stem,
        local(0, -16, -31),
    )
    for k in range(3):
        mesh(
            "SwitchRidge",
            [
                [local(x, -8 + 2.55 * k + 0.55 * cos(a) * r, -47.45 + 0.49 * sin(a) * r) for a in angles]
                for x, r in [(-10, 0.1), (-9, 1), (9, 1), (10, 0.1)]
            ],
            stem,
            local(0, -16, -31),
        )

    from glazing import Screen
    from wipers import world

    pane = Screen(False)
    location = Vector((-52.5, 524))
    axis = -pane.normal(location)
    mount = world(pane.uv(location) + pane.thickness * axis) * 0.001
    u = axis.cross(Vector((0, 0, 1))).normalized()
    v = axis.cross(u)

    def circle(p, x, y, r):
        return [p + 0.001 * r * (cos(a) * x + sin(a) * y) for a in angles]

    mesh(
        "Base",
        [
            circle(mount + axis * (d * 0.001), u, v, r)
            for d, r in [(-0.55, 20), (0.4, 21.6), (1.6, 21.6), (2.2, 21.3)]
        ],
        black,
        mount,
    )
    mesh(
        "Socket",
        [
            circle(mount + axis * (d * 0.001), u, v, r)
            for d, r in [
                (1.8, 21),
                (2.1, 22.4),
                (3.1, 22.7),
                (12, 22),
                (14.6, 21),
                (17, 19),
                (19, 16.9),
                (20.5, 12.8),
                (21.2, 10.6),
            ]
        ],
        stem,
        mount,
    )
    path = [
        mount + axis * 0.017,
        mount + axis * 0.022,
        mount + axis * 0.027,
        Vector((-0.045, -0.444, 1.226)),
        Vector((-0.046, -0.435, 1.219)),
        Vector((-0.047, -0.421, 1.213)),
        Vector((-0.048, -0.404, 1.209)),
        pivot - normal * 0.012,
        pivot,
    ]
    rings = []
    for i, r in enumerate([14, 12, 10.8, 10, 9.7, 9.3, 8.6, 7.7, 7.6]):
        direction = (path[min(i + 1, len(path) - 1)] - path[max(0, i - 1)]).normalized()
        y = direction.cross(u).normalized()
        rings.append(circle(path[i], y.cross(direction), y, r))
    mesh("Neck", rings, stem, mount)
    mesh(
        "Ball",
        [
            circle(pivot + normal * 0.001 * d, right, up, (11.5**2 - d * d) ** 0.5)
            for d in [11.49 * sin(0.5 * tau * (i / 24 - 0.5)) for i in range(25)]
        ],
        stem,
    )
    mesh(
        "Retainer",
        [
            circle(pivot + normal * 0.001 * d, right, up, r)
            for d, r in [(-1, 15), (-3, 15), (-5.3, 14), (-6, 13), (-6, 10), (-5.4, 9.7), (-1, 9.7)]
        ],
        black,
        loop=True,
    )
    return parts
