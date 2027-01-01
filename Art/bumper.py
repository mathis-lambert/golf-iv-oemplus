"""Standard 1J front valance. Local design stations in millimetres, nose towards -Y."""

from math import hypot
import bpy
from mathutils import Vector
import bmesh
from wheels import geometry

# Cross-sections from grille centre out to the arch. The skin joins the upper
# panel under the black impact strip. Each station is (X, forward distance).
STATIONS = (
    0,
    150,
    250,
    350,
    400,
    450,
    500,
    550,
    600,
    650,
    700,
    750,
    800,
    850,
    900,
    950,
    1000,
    1020,
    1040,
)
UPPER = (
    (0, 2064),
    (150, 2060),
    (250, 2056),
    (350, 2049),
    (400, 2043),
    (450, 2034),
    (500, 2022),
    (550, 2006),
    (600, 1987),
    (650, 1965),
    (700, 1936),
    (744, 1901),
    (777, 1849),
    (791, 1790),
    (795, 1728),
    (799, 1665),
    (811, 1597),
    (829, 1556),
    (838, 1505),
)
LOWER = (
    (0, 2008),
    (150, 2004),
    (250, 1999),
    (350, 1991),
    (400, 1985),
    (450, 1976),
    (500, 1963),
    (550, 1947),
    (600, 1927),
    (649, 1906),
    (692, 1880),
    (729, 1848),
    (758, 1809),
    (773, 1760),
    (781, 1705),
    (787, 1653),
    (797, 1598),
    (814, 1564),
    (815, 1546),
)


def sample(keys, values, t):
    """Cubic interpolation through measured cross-sections with shared tangents."""
    i = next(i for i in range(len(keys) - 1) if t <= keys[i + 1])
    a, b = max(0, i - 1), min(len(keys) - 1, i + 2)
    span = keys[i + 1] - keys[i]
    p = (t - keys[i]) / span
    m = (values[i + 1] - values[a]) * span / (keys[i + 1] - keys[a])
    n = (values[b] - values[i]) * span / (keys[b] - keys[i])
    return (values[i] * (1 + 2 * p) + m * p) * (1 - p) ** 2 + (
        values[i + 1] * (3 - 2 * p) - n * (1 - p)
    ) * p * p


def point(t, z, recess=0):
    # Positive recess is measured into the shell. Apertures gently narrow below.
    u = abs(t)
    f = sample((104, 130, 183, 212, 330, 390, 430, 456), (-0.28, -0.20, -0.06, 0, 0.60, 0.90, 0.98, 1), z)
    x, y = [
        sample(STATIONS, [a + (b - a) * f for a, b in zip(low, high)], u)
        for low, high in zip(zip(*LOWER), zip(*UPPER))
    ]
    if u > 1000:
        edge = sample(
            (104, 130, 183, 212, 330, 390, 430, 456), (1546, 1546, 1546, 1546, 1542, 1532, 1518, 1505), z
        )
        y += (edge - (1546 - 41 * f)) * ((u - 1000) / 40) ** 2
    side = min(1, max(0, (u - 480) / 360))
    x -= side * recess
    y -= (1 - 0.87 * side**2) * recess
    x -= min(1, u / 320) * max(0, 320 - z) * 0.064 * min(1, max(0, (950 - u) / 200))
    return ((x if t >= 0 else -x) * 0.001, -y * 0.001, z * 0.001)


def line(a, b, n):
    return [a + (b - a) * i / n for i in range(n + 1)]


def surface(parts, label, rows, mat, loop=False):
    width = len(rows[0])
    faces = []
    for i in range(len(rows) - 1):
        for j in range(width if loop else width - 1):
            a = i * width + j
            b = i * width + (j + 1) % width
            faces.append((a, b, b + width, a + width))
    obj = geometry("Street_" + label, [v for row in rows for v in row], faces, mat)
    # BMesh cannot infer the outside of an open shell. Orient it explicitly for USD.
    outward = Vector((sum(v[0] for v in rows[0]) / width, 1 if label == "WheelReturn" else -1, 0))
    if sum(f.normal.dot(outward) * f.area for f in obj.data.polygons) < 0:
        obj.data.flip_normals()
    parts.append(obj)
    return obj


def band(parts, label, a, b, levels, mat):
    ts = line(a, b, max(4, round((b - a) / 10)))
    surface(parts, label, [[point(t, z, d) for t in ts] for z, d in levels], mat)


def opening(parts, label, frame, slot, paint, plastic, rib, supports):
    a, b, lo, hi = frame
    left, right, bottom, top, r = slot
    w, h = round((b - a) / 6), round((hi - lo) / 4)
    # Radial projection from a square corner yields matching loops on the return lip.
    edges = (
        [(u, -1) for u in line(-1, 1, w)[:-1]]
        + [(1, v) for v in line(-1, 1, h)[:-1]]
        + [(u, 1) for u in line(1, -1, w)[:-1]]
        + [(-1, v) for v in line(1, -1, h)[:-1]]
    )

    def rim(margin, depth):
        result = []
        for u, v in edges:
            x = (left + right) / 2 + u * ((right - left) / 2 + margin)
            z = (top + bottom) / 2 + v * ((top - bottom) / 2 + margin)
            dx = x - min(max(x, left + r), right - r)
            dz = z - min(max(z, bottom + r), top - r)
            if label in ("Left", "Right"):
                x -= (1 if x > 0 else -1) * max(0, 285 - z) ** 2 * 0.0033 * min(1, max(0, (abs(x) - 530) / 176))
            d = hypot(dx, dz)
            if d > r + margin:
                x += dx * ((r + margin) / d - 1)
                z += dz * ((r + margin) / d - 1)
            result.append(point(x, z, depth))
        return result

    outside = [point((a + b + u * (b - a)) / 2, (lo + hi + v * (hi - lo)) / 2) for u, v in edges]
    surface(
        parts,
        label + "Reveal",
        [outside] + [rim(m, d) for m, d in [(5, 0), (2, 0.4), (0.5, 1.6), (0, 3.8), (0, 9), (0.6, 21)]],
        paint,
        True,
    )
    surface(
        parts,
        label + "Frame",
        [rim(m, d) for m, d in [(1, 13), (-0.8, 11), (-2, 10.8), (-4, 11.4), (-5, 13.2), (-5, 36)]],
        plastic,
        True,
    )
    band(parts, label + "Duct", left, right, [(bottom, 35), (top, 35)], plastic)
    if label != "Chin":
        for k in (1, 2):
            z = bottom + (top - bottom) * k / 3
            inset = max(0, 285 - z) ** 2 * 0.0033
            band(
                parts,
                label + "Vane",
                left + (inset if left < -650 else 3),
                right - (inset if right > 650 else 3),
                [
                    (z + dz, d)
                    for dz, d in [
                        (-4, 33),
                        (-2.7, 15),
                        (-2.2, 11),
                        (-1.3, 10),
                        (0.9, 10),
                        (2, 10.7),
                        (2.7, 13),
                        (4, 33),
                    ]
                ],
                rib,
            )
    for i in range(1, supports + 1):
        x = left + (right - left) * i / (supports + 1)
        surface(
            parts,
            label + "Web",
            [
                [
                    point(x + dx, z, d)
                    for dx, d in [(-4, 36), (-3.1, 18), (-1.9, 16), (1.9, 16), (3.1, 18), (4, 36)]
                ]
                for z in line(bottom + 3, top - 3, 10)
            ],
            plastic,
        )


def build(parts, rubber, paint, metal):
    # Preserve the complete R32 bumper when Sport is selected. Keep the original
    # bonnet and headlamp mating edges for Street, cut below the impact strip.
    donor = next(o for o in parts if o.name.startswith("BumperFront_Cut.034"))
    lip = next(o for o in parts if o.name.startswith("BumperFront_Cut.030"))
    for o in (donor, lip):
        o.name = "Sport_" + o.name
    upper = donor.copy()
    upper.data = donor.data.copy()
    upper.name = "Street_BumperUpper"
    bpy.context.collection.objects.link(upper)
    bm = bmesh.new()
    bm.from_mesh(upper.data)
    bmesh.ops.bisect_plane(
        bm,
        geom=bm.verts[:] + bm.edges[:] + bm.faces[:],
        plane_co=(0, 0, 0.456),
        plane_no=(0, 0, 1),
        clear_inner=True,
    )
    bm.to_mesh(upper.data)
    bm.free()
    parts.append(upper)

    band(parts, "Apron", -1040, 1040, [(z, 0) for z in line(343, 456, 14)], paint)
    opening(parts, "Centre", (-403, 403, 188, 343), (-379, 379, 205, 306, 10), paint, rubber, metal, 4)
    for s, side in ((1, "Left"), (-1, "Right")):
        opening(
            parts,
            side,
            (403, 766, 188, 343) if s > 0 else (-766, -403, 188, 343),
            (428, 724, 206, 305, 15) if s > 0 else (-724, -428, 206, 305, 15),
            paint,
            rubber,
            metal,
            1,
        )
        band(parts, "Return", s * 766, s * 1040, [(z, 0) for z in line(188, 343, 18)], paint)
        band(parts, "Spoiler", s * 403, s * 1040, [(z, 0) for z in line(121, 182, 10)], rubber)
        # Rolled return over the wheelhouse liner, visible in profile.
        surface(
            parts,
            "WheelReturn",
            [
                [point(s * t, z, d) for t, d in [(1040, 0), (1040, 2), (1039, 4), (1039, 14), (1039, 24)]]
                for z in line(183, 456, 24)
            ],
            paint,
        )
    band(parts, "ApronRoll", -1040, 1040, [(188, 0), (185, 0.4), (183, 2), (182.7, 6)], paint)
    band(parts, "SpoilerJoin", -1040, 1040, [(183, 6), (183, 3), (182.5, 1), (182, 0)], rubber)
    opening(parts, "Chin", (-403, 403, 121, 182), (-367, 367, 140, 171, 8), rubber, rubber, metal, 4)
    band(
        parts,
        "SpoilerEdge",
        -1040,
        1040,
        [(121, 0), (117, 1), (114, 4), (113, 9), (114, 30), (119, 52)],
        rubber,
    )
