"""Standard 1J hatch rear apron, local section dimensions in millimetres."""

import bmesh
import bpy
from bumper import sample
from wheels import geometry

# Developed length around one half of the rear bumper. Densify only the
# corners of the plate seat, the quarter panel return and the arch flange.
STATIONS = (
    0,
    130,
    225,
    260,
    310,
    400,
    450,
    500,
    550,
    600,
    650,
    700,
    742,
    771,
    806,
    846,
    896,
    946,
    996,
    1030,
    1060,
    1084,
    1097,
    1112,
    1128,
)
UPPER = (
    (0, 2070),
    (130, 2070),
    (225, 2068),
    (260, 2067),
    (310, 2065),
    (400, 2062),
    (450, 2057),
    (500, 2048),
    (550, 2035),
    (600, 2018),
    (650, 1995),
    (700, 1965),
    (735, 1931),
    (758, 1892),
    (776, 1855),
    (789, 1816),
    (796, 1766),
    (800, 1716),
    (804, 1666),
    (809, 1633),
    (823, 1604),
    (835, 1582),
    (840, 1568),
    (841, 1548),
    (835, 1523),
)
LOWER = (
    (0, 2009),
    (130, 2007),
    (225, 2004),
    (260, 2003),
    (310, 2001),
    (400, 1994),
    (450, 1988),
    (500, 1978),
    (550, 1965),
    (600, 1947),
    (650, 1924),
    (691, 1897),
    (726, 1867),
    (747, 1838),
    (763, 1810),
    (775, 1780),
    (782, 1744),
    (787, 1707),
    (790, 1678),
    (792, 1661),
    (795, 1647),
    (797, 1635),
    (797, 1629),
    (795, 1624),
    (791, 1621),
)
DEPTHS = (166, 190, 218, 249, 265, 300, 330, 365, 400, 436, 470, 505)
RATIO = (-0.62, -0.40, -0.15, 0, 0.13, 0.32, 0.48, 0.63, 0.76, 0.86, 0.945, 1)
ARCH = (1634, 1632, 1630, 1628, 1628, 1624, 1619, 1610, 1596, 1577, 1551, 1523)


def eased(t):
    t = min(1, max(0, t))
    return t * t * (3 - 2 * t)


def section(u, height, recess=0):
    t = abs(u)
    z = height + 5 * eased((t - 600) / 400) * eased((366 - height) / 115)
    k = sample(DEPTHS, RATIO, z)
    # Keep the underside from curling back over the wheel opening.
    if k < 0:
        k *= 1 - eased((t - 910) / 155)
    x, y = (
        sample(STATIONS, [a + (b - a) * k for a, b in zip(low, high)], t)
        for low, high in zip(zip(*LOWER), zip(*UPPER))
    )
    # Follow the upswept rear edge of the wheel opening.
    y += (sample(DEPTHS, ARCH, z) - (1621 - 98 * k)) * eased((t - 950) / 178)
    # Continuous shoulder into the plate pocket. Its two lower corners soften
    # as the surface curls underneath, leaving a narrow ledge below the plate.
    width = 261 + 0.058 * (505 - height)
    pocket = 1 - eased((t - width + 10) / 24)
    floor = eased((height - 357) / 28)
    y -= pocket * floor * (y - 2041 + 0.020 * (505 - height))
    # End the return tangent to the arch. Recess is inward at every station.
    blend = eased((t - 665) / 180)
    x -= blend * recess
    y -= (1 - blend) * recess
    return ((x if u >= 0 else -x) * 0.001, y * 0.001, z * 0.001)


def panel(parts, name, grid, material, return_edge=False):
    cols = len(grid[0])
    faces = []
    for row in range(len(grid) - 1):
        for j in range(cols - 1):
            a = row * cols + j
            faces.append((a, a + cols, a + cols + 1, a + 1))
    obj = geometry("Street_Rear" + name, [p for row in grid for p in row], faces, material)
    # The return flanges face the tyre. Open skins do not enclose a volume
    # for BMesh to determine the outside from.
    if (sum(p.normal.y * p.area for p in obj.data.polygons) > 0) == return_edge:
        obj.data.flip_normals()
    parts.append(obj)


def build(parts, rubber, paint):
    donor = next(o for o in parts if o.name.startswith("BumperBack."))
    donor.name = "Sport_" + donor.name
    upper = donor.copy()
    upper.data = donor.data.copy()
    upper.name = "Street_RearUpper"
    bpy.context.collection.objects.link(upper)
    bm = bmesh.new()
    bm.from_mesh(upper.data)
    bmesh.ops.bisect_plane(
        bm,
        geom=bm.verts[:] + bm.edges[:] + bm.faces[:],
        plane_co=(0, 0, 0.503),
        plane_no=(0, 0, 1),
        clear_inner=True,
    )
    # The original sport shoulder pinches inwards between the wheel arch
    # and the corner. Blend out that scallop under the standard rub strip.
    for v in bm.verts:
        x, y, z = v.co
        if abs(x) > 0.72 and 1.623 < y < 1.891:
            dx = sample(
                (1.623, 1.66, 1.71, 1.765, 1.82, 1.86, 1.891),
                (0, 0.013, 0.027, 0.021, 0.012, 0.003, 0),
                y,
            )
            v.co.x += (dx if x > 0 else -dx) * eased((0.566 - z) / 0.050)
    bm.to_mesh(upper.data)
    bm.free()
    parts.append(upper)

    half = [
        *range(0, 241, 20),
        *range(244, 289, 4),
        *range(300, 721, 15),
        *range(732, 1057, 12),
        1066,
        1076,
        1085,
        1092,
        1098,
        1105,
        1113,
        1121,
        1125,
        1128,
    ]
    arc = [-t for t in reversed(half[1:])] + half
    paint_profile = [
        (247, 7),
        (248, 4),
        (249, 1.8),
        (251, 0.35),
        (254, 0),
        *[(z, 0) for z in range(260, 357, 12)],
        *[(z, 0) for z in range(360, 389, 4)],
        *[(z, 0) for z in range(396, 505, 12)],
        (505, 0),
    ]
    lip_profile = [
        (172, 77),
        (168, 56),
        (167, 41),
        (168, 33),
        (170, 27),
        (174, 21),
        (181, 15),
        (191, 10),
        (207, 6),
        (221, 4),
        (235, 3),
        (242, 3),
        (245, 3.8),
        (246, 5.6),
        (247, 9),
        (249, 14),
    ]
    for name, profile, mat in (("Apron", paint_profile, paint), ("Valance", lip_profile, rubber)):
        panel(parts, name, [[section(t, z, d) for t in arc] for z, d in profile], mat)
    for sign, side in ((1, "L"), (-1, "R")):
        for name, profile, mat in (("Arch", paint_profile, paint), ("Lip", lip_profile, rubber)):
            panel(
                parts,
                name + side,
                [[section(sign * 1128, z, d + i) for i in (0, 2, 6, 12, 23)] for z, d in profile],
                mat,
                return_edge=True,
            )
