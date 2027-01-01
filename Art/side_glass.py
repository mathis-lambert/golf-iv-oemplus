"""Glass runs, waist seals, quarter light and mirror sail, three and five doors."""

import bpy
from coachwork import surface, path, outline
from sculpt import spline, smooth
from mathutils import Vector

# Each contour follows the painted hem, counterclockwise in the side elevation.
FRONT = [
    (-484, 831),
    (-460, 821),
    (-300, 825),
    (-20, 834),
    (204, 839),
    (334, 840),
    (370, 847),
    (388, 867),
    (396, 910),
    (412, 1034),
    (432, 1168),
    (437, 1216),
    (430, 1238),
    (410, 1248),
    (320, 1251),
    (175, 1249),
    (-10, 1237),
    (-124, 1222),
    (-212, 1199),
    (-287, 1163),
    (-369, 1115),
    (-437, 1071),
    (-482, 1039),
    (-493, 1019),
    (-495, 950),
    (-495, 855),
    (-493, 840),
]
REAR = [
    (506, 882),
    (510, 863),
    (533, 854),
    (681, 857),
    (856, 863),
    (1041, 869),
    (1221, 876),
    (1308, 882),
    (1348, 888),
    (1369, 906),
    (1372, 931),
    (1358, 976),
    (1317, 1057),
    (1267, 1140),
    (1224, 1202),
    (1200, 1227),
    (1177, 1236),
    (1128, 1241),
    (968, 1248),
    (780, 1251),
    (637, 1251),
    (584, 1246),
    (554, 1234),
    (541, 1198),
    (529, 1103),
    (512, 950),
]


def sill(y):
    return 850 + 0.037 * (y - 338)


def pillar(z):
    # Straight above the shoulder. The lower return meets the rocker.
    if z >= 850:
        return 338 + 0.107 * (z - 850)
    return spline(
        [(235, 239), (309, 285), (390, 318), (475, 331), (720, 334), (805, 335), (850, 338), (895, 343)], z
    )


# Original seam coordinates, in millimetres. Each side of the gap is
# registered independently so the gap cannot taper away below the roof.
LEADING = [
    (236, 375),
    (268, 402),
    (308, 429),
    (343, 443),
    (381, 455),
    (420, 465),
    (460, 472),
    (499, 477),
    (573, 481),
    (608, 482),
    (679, 480),
    (766, 476),
    (842, 474),
    (895, 479),
    (953, 486),
    (1034, 497),
    (1124, 509),
    (1197, 518),
    (1234, 523),
    (1265, 528),
    (1292, 531),
    (1312, 535),
]
TRAILING = [
    (236, 376),
    (268, 403),
    (309, 432),
    (345, 446),
    (382, 458),
    (421, 468),
    (461, 475),
    (500, 480),
    (574, 485),
    (609, 485),
    (680, 483),
    (767, 479),
    (842, 477),
    (891, 481),
    (955, 490),
    (1038, 500),
    (1117, 509),
    (1177, 516),
    (1211, 520),
    (1242, 525),
    (1254, 526),
    (1276, 529),
    (1290, 526),
]


def aperture(y, z, five, front=False):
    """Warp the two metal pressings onto the same belt and B-pillar axes."""
    window = smooth(716, 840, z)
    # Pin the donor's roof/hatch mating edge (Y=1457 at the crown). The
    # quarter opening recedes towards the roof, so taper earlier up high.
    taper = smooth(970, 1245, z)
    fade = smooth(1560 - 120 * taper, 1374 - 158 * taper, y)
    corner = smooth(890, 1220, y) * fade * window
    shift = corner * (90 - 34 * smooth(936, 1220, z))
    if not five:
        return y - shift, z + corner * 8 * smooth(1190, 898, z)
    # The five-door quarter light ends inside the rear door.
    end = smooth(638, 1190, y) * fade
    shift += (115 + 18 * smooth(930, 1095, z)) * window * end
    raw = spline(LEADING if front else TRAILING, z)
    dy = y - raw
    reach = 872 + 570 * smooth(555, 870, z)
    if front:
        weight = smooth(-545, 310, y)
        edge = pillar(z) - 1.9 + 1.75 * smooth(1284, 1293, z)
        # Narrow the oversized trailing flange of the donor's long front door.
        reshape = -0.40 * dy * smooth(-385, -100, dy) * window
    else:
        weight = smooth(reach, 555, y) * smooth(-335, -5, dy)
        edge = pillar(z) + 1.9 - 1.75 * smooth(1284, 1293, z)
        reshape = 0.86 * max(0, dy) * smooth(219, 30, dy) * window
    y = y - shift + (edge - raw + reshape) * weight
    # Keep both lower metal hems behind the scraper lip all the way to C.
    z += (
        (sill(y) - (840 + 0.034 * (y if not front else y + 80)))
        * smooth(735, 835, z)
        * smooth(965, 878, z)
        * smooth(-720, -465, y)
        * smooth(1470, 1140, y)
    )
    return y, z


def contour_five(rear):
    """Outer edge of the seal. Cubic tangencies keep both lips within each bend."""
    # Y,Z in mm. Each span uses two handle points then its endpoint.
    # No vertex snapping after sampling: that would crease the inner sweep.
    if rear:
        start = (425, sill(425))
        spans = [
            ((618, sill(618)), (907, sill(907)), (1116, sill(1116)), 25),
            ((1143, 880), (1157, 894), (1157, 916), 11),
            ((1157, 956), (1104, 1064), (1052, 1145), 18),
            ((1016, 1201), (998, 1232), (953, 1236), 9),
            ((806, 1249), (629, 1251), (474, 1249), 22),
            ((443, 1248.6), (424.0, 1239), (pillar(1207) + 46, 1207), 12),
            ((pillar(1090) + 46, 1090), (pillar(976) + 46, 976), (pillar(892) + 46, 892), 18),
            ((385.9, 868), (397, 852.2), start, 12),
        ]
    else:
        start = (-452, sill(-452))
        spans = [
            ((-298, sill(-298)), (104, sill(104)), (254, sill(254)), 24),
            ((280, 848.83), (295, 860), (pillar(889) - 46, 889), 12),
            ((pillar(983) - 46, 983), (pillar(1119) - 46, 1119), (pillar(1205) - 46, 1205), 18),
            ((332.95, 1232), (318, 1249), (290, 1249), 13),
            ((88, 1249), (-99, 1235), (-211, 1197), 19),
            ((-307, 1164.4), (-404, 1091), (-475, 1041), 14),
            ((-491, 1029.7), (-495, 1016), (-495, 996), 8),
            ((-495, 956), (-495, 902), (-495, 862), 9),
            ((-495, 833), (-480, 819.75), start, 12),
        ]
    p = Vector(start)
    loop = []
    for c1, c2, last, count in spans:
        a, b, q = Vector(c1), Vector(c2), Vector(last)
        for k in range(count):
            t = k / count
            u = 1 - t
            loop.append(u**3 * p + 3 * u * u * t * a + 3 * u * t * t * b + t**3 * q)
        p = q
    return loop


def width(y, z, rear):
    x = spline(
        [
            (812, 756),
            (857, 748),
            (918, 726),
            (972, 704),
            (1037, 674),
            (1102, 641),
            (1162, 609),
            (1215, 580),
            (1250, 560),
            (1270, 550),
        ],
        z,
    )
    if rear:
        return x + 6.6 - 9 * smooth(820, 1170, y) - 2 * smooth(1140, 1260, z)
    return x - 4.5 * smooth(200, 414, y) - 8 * smooth(-350, -680, y)


def sealing_face(y, z, rear):
    """Pressing depth at the lip, in the unscaled body frame."""
    base = width(y, z, rear)
    if rear:
        lift = 6.9 * smooth(636, 1076, y) * smooth(1030, 886, z)
        return base + lift + 1.6
    lift = 7.1 * smooth(-116, 290, y)
    return base + lift + 1.6


def divider(z):
    return pillar(z) + 555


def split_glass(loop, direction):
    """Clip the moving and fixed panes into opposite slots in the guide."""
    clipped = []
    for a, b in zip(loop[-1:] + loop[:-1], loop):
        da = direction * (a.x - divider(a.y)) - 3
        db = direction * (b.x - divider(b.y)) - 3
        if (da >= 0) != (db >= 0):
            clipped.append(a.lerp(b, da / (da - db)))
        if db >= 0:
            clipped.append(b)
    # Sample the new edge along the bowed surface of the door.
    result = []
    for a, b in zip(clipped, clipped[1:] + clipped[:1]):
        count = max(1, int(abs(a.y - b.y) / 12))
        result.extend(a.lerp(b, i / count) for i in range(count))
    return result


def side(parts, tag, five, s, rear, rubber, satin, black):
    template = REAR if rear else FRONT
    contour = contour_five(rear) if five else path([aperture(y, z, False) for y, z in template], 4)
    name = tag + "_Windows" + ("Rear" if rear else "Front") + ("_L" if s == 1 else "_R")

    def at(p, d):
        y, z = p
        return (s * ((sealing_face(y, z, rear) if five else width(y, z, rear)) + d), y, z)

    # A deep flocked channel and two lips. The lower scraper has a broader heel.
    track, lip, edge, glass = [], [], [], []
    for p, out in outline(contour):
        amount = 16.8 + 2.8 * max(0, -out.y)
        inside = p - out * amount

        def rail(u, d):
            return at(p - out * u, d)

        flange = 17 if five else 8
        track.append(
            [
                rail(-flange, -24),
                rail(-flange, -18),
                rail(-5, -12),
                rail(-3, -8),
                rail(-1, -1.2),
                rail(0, 0.6),
                rail(2, 1.3),
                rail(4, 1.35),
                rail(6, 0.45),
                rail(amount - 5, 0),
                rail(amount - 3, -0.6),
                rail(amount - 2, -3),
                rail(amount - 2, -14),
                rail(amount + 2, -17),
                rail(amount + 2, -24),
            ]
        )
        lip.append(
            [
                rail(amount - 6, -3),
                rail(amount - 5, 0.5),
                rail(amount - 4, 1),
                rail(amount - 2.7, 1.1),
                rail(amount, 0.3),
                rail(amount + 1, -1.1),
                rail(amount + 1, -3.3),
                rail(amount, -4.2),
            ]
        )
        edge.append([rail(-1, -4.2), rail(-2, -1.3), rail(-1, 0.1), rail(-0.2, 0), rail(0, -3.4)])
        glass.append(inside + out * 6)
    for label, rows, mat in (("Channel", track, rubber), ("Blade", lip, satin), ("Reveal", edge, black)):
        parts.append(surface(name + "_" + label, rows, mat, wrap=True, ring=True))
    panes = [("_Pane", glass)]
    if rear and five:
        panes = [("_Pane", split_glass(glass, -1)), ("_Quarter", split_glass(glass, 1))]
    for suffix, loop in panes:
        center = sum(loop, Vector((0, 0))) / len(loop)
        scales = [0.0001] + [i / 12 for i in range(1, 13)]
        layers = [
            [at(center.lerp(p, f), d) for p in loop]
            for d, levels in ((-3.6, scales), (-7.3, reversed(scales)))
            for f in levels
        ]
        parts.append(
            surface(
                name + suffix,
                layers,
                bpy.data.materials["GlassTinted" if rear else "Glass"],
                wrap=True,
                cap=True,
            )
        )
    if rear and five:
        rows = []
        for i in range(24):
            z = 890.7 + i * (1222.4 - 890.7) / 23
            y = divider(z)
            rows.append(
                [
                    at((y + u, z), d)
                    for u, d in [
                        (-11, -15),
                        (-11, -2),
                        (-10, 0),
                        (-8, 0.8),
                        (-7, 1),
                        (-6, 0.3),
                        (6, 0.3),
                        (7, 1),
                        (8, 0.8),
                        (10, 0),
                        (11, -2),
                        (11, -15),
                    ]
                ]
            )
        parts.append(surface(name + "_Runner", rows, rubber, wrap=True, cap=True))


def center_post(parts, s, rubber):
    rows = []
    for z in [765, 811, *range(850, 1260, 15), 1262, 1277, 1289, 1295, 1301, 1307, 1311]:
        x = (
            width(pillar(z), z, True)
            if z < 1250
            else spline([(1250, 565), (1270, 553), (1280, 546), (1290, 535), (1301, 512), (1311, 483)], z)
        )
        span = 15 + smooth(1250, 1305, z) * 47
        section = [(-1, -22), (-1, -11), (-0.65, -7), (-0.16, -5), (0.16, -5), (0.65, -7), (1, -11), (1, -22)]
        # This is the fixed web behind both moving frames. Keep it on the
        # pillar, inboard of the stampings and their rubber returns.
        rows.append([(s * (x - 65 + d), pillar(z) + u * span, z) for u, d in section])
    parts.append(surface("Five_TrimPillar_" + ("L" if s > 0 else "R"), rows, rubber, wrap=True, cap=True))


def build(parts, material, rubber):
    satin = material("GlassRunSatin", (0.011, 0.012, 0.013), 0.04, 0.35)
    black = material("Flocked", (0.0028, 0.0028, 0.003), 0, 0.82)
    for s in (-1, 1):
        center_post(parts, s, black)
        for style in ("Five", "Three"):
            for rear in (False, True):
                side(parts, style, style == "Five", s, rear, rubber, satin, black)
