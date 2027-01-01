"""Moving door hems and fixed aperture returns. Body coordinates in mm, +Y aft."""

from mathutils import Vector
from coachwork import surface, oval, path
from math import cos, tau
from sculpt import smooth
import window_returns

PIN_X = 790
PIN_FRONT = -675
PIN_REAR = 405


# Corresponding stations of the outer folded edge and the inner gasket land.
# The stampings are asymmetric in elevation. Only left/right hand is mirrored.
FRONT = [
    ((751, -782, 294), (716, -656, 374)),
    ((751, -762, 280), (712, -625, 339)),
    ((752, -657, 280), (709, -556, 327)),
    ((752, -349, 283), (708, -332, 328)),
    ((752, -65, 288), (708, -71, 333)),
    ((752, 117, 291), (708, 98, 337)),
    ((752, 196, 291), (709, 178, 342)),
    ((751, 233, 294), (710, 213, 358)),
    ((748, 254, 316), (710, 236, 394)),
    ((739, 277, 355), (710, 258, 446)),
    ((757, 311, 432), (710, 278, 530)),
    ((771, 328, 518), (709, 283, 592)),
    ((774, 331, 620), (709, 284, 663)),
    ((770, 332, 746), (710, 285, 793)),
    ((761, 332, 817), (712, 287, 847)),
    ((748, 333, 887), (713, 290, 896)),
    ((731, 339, 954), (697, 302, 954)),
    ((698, 347, 1033), (664, 310, 1033)),
    ((662, 355, 1111), (628, 319, 1111)),
    ((611, 366, 1208), (579, 329, 1208)),
    ((552, 377, 1319), (523, 335, 1296)),
    ((520, 382, 1363), (505, 330, 1322)),
    ((497, 387, 1395), (495, 313, 1332)),
    ((497, 347, 1399), (494, 286, 1335)),
    ((497, 183, 1394), (494, 163, 1332)),
    ((498, 12, 1386), (496, 4, 1321)),
    ((503, -152, 1365), (507, -134, 1299)),
    ((511, -260, 1330), (521, -249, 1261)),
    ((539, -362, 1265), (552, -352, 1202)),
    ((593, -501, 1165), (600, -469, 1122)),
    ((646, -653, 1060), (648, -594, 1029)),
    ((676, -743, 996), (677, -656, 972)),
    ((689, -772, 970), (686, -667, 950)),
    ((712, -781, 936), (695, -671, 919)),
    ((732, -788, 900), (707, -672, 882)),
    ((754, -797, 840), (713, -674, 827)),
    ((769, -802, 755), (715, -674, 752)),
    ((775, -804, 648), (715, -673, 643)),
    ((773, -803, 540), (715, -673, 536)),
    ((763, -796, 441), (715, -670, 444)),
    ((743, -788, 364), (716, -666, 406)),
]

REAR = [
    ((751, 247, 301), (711, 366, 399)),
    ((763, 258, 299), (710, 403, 360)),
    ((788, 335, 299), (708, 483, 342)),
    ((789, 503, 299), (709, 563, 341)),
    ((796, 702, 299), (710, 688, 343)),
    ((805, 805, 299), (711, 763, 350)),
    ((814, 849, 301), (712, 795, 368)),
    ((827, 876, 314), (712, 813, 392)),
    ((836, 892, 355), (711, 820, 433)),
    ((839, 907, 432), (710, 833, 497)),
    ((838, 927, 496), (709, 854, 548)),
    ((836, 989, 601), (709, 912, 639)),
    ((817, 1086, 715), (709, 996, 731)),
    ((791, 1180, 816), (711, 1084, 821)),
    ((777, 1205, 867), (715, 1127, 877)),
    ((765, 1215, 913), (716, 1146, 918)),
    ((751, 1216, 956), (711, 1150, 954)),
    ((720, 1201, 1032), (682, 1138, 1024)),
    ((682, 1164, 1111), (646, 1101, 1102)),
    ((632, 1111, 1208), (602, 1050, 1192)),
    ((583, 1057, 1295), (558, 1000, 1270)),
    ((560, 1030, 1331), (535, 977, 1298)),
    ((548, 1000, 1350), (528, 950, 1313)),
    ((544, 935, 1358), (523, 902, 1319)),
    ((550, 805, 1364), (521, 798, 1323)),
    ((551, 646, 1368), (522, 643, 1327)),
    ((550, 490, 1371), (523, 511, 1329)),
    ((550, 409, 1371), (524, 454, 1326)),
    ((541, 389, 1369), (526, 439, 1321)),
    ((556, 382, 1319), (530, 425, 1299)),
    ((620, 370, 1208), (588, 411, 1208)),
    ((667, 359, 1111), (635, 401, 1111)),
    ((702, 351, 1032), (670, 393, 1032)),
    ((734, 343, 954), (702, 390, 954)),
    ((747, 339, 914), (711, 389, 914)),
    ((757, 337, 866), (711, 389, 866)),
    ((770, 336, 783), (710, 389, 783)),
    ((779, 335, 644), (709, 394, 644)),
    ((775, 333, 540), (709, 397, 540)),
    ((761, 314, 432), (710, 393, 454)),
    ((745, 296, 385), (711, 384, 430)),
    ((744, 275, 349), (711, 368, 413)),
]


def stations(rear, three):
    if rear:
        return REAR
    if not three:
        # Five-door cant rail is fixed. The moving frame sits below the gutter.
        return (
            FRONT[:21]
            + [
                ((551, 381, 1358), (513, 333, 1319)),
                ((550, 380, 1369), (506, 323, 1328)),
                ((550, 347, 1370), (504, 290, 1330)),
                ((547, 183, 1368), (502, 163, 1327)),
                ((547, 12, 1360), (503, 4, 1317)),
                ((552, -152, 1338), (515, -134, 1293)),
                ((573, -260, 1298), (532, -249, 1253)),
                ((603, -362, 1241), (563, -352, 1195)),
                ((646, -501, 1146), (605, -469, 1112)),
                ((687, -653, 1045), (650, -594, 1026)),
                ((700, -743, 993), (677, -656, 972)),
            ]
            + FRONT[32:]
        )
    # Long front door. The A-pillar and hinge line are common to both bodies.
    offset = []
    for a, b in FRONT:
        x, y, z = a
        h, u, v = b
        shift = 148 * smooth(-635, 260, y) if z > 975 else 148 * smooth(-535, 237, y)
        offset.append(((x, y + shift, z), (h, u + shift, v)))
    return offset


def cross_sections(rear, three):
    outer, inner = zip(*stations(rear, three))
    rim, land = path(outer, 4), path(inner, 4)
    for i, (p, q) in enumerate(zip(rim, land)):
        tangent = land[(i + 1) % len(land)] - land[i - 1]
        normal = Vector((0, tangent.z, -tangent.y)).normalized()
        yield p, q, normal


def relief(rows, three, rear_reveal=False):
    """Fixed metal and lining step inboard around the leading edges' swept arcs."""

    def point(x, y, z):
        inset = 0
        if not three:
            # At the foot of the B-pillar the rear door extends below both hinges.
            inset = 86 * smooth(224, 335, y) * smooth(510, 398, y) * smooth(488, 275, z)
            if rear_reveal:
                inset += 75 * smooth(376, 300, z) * smooth(494, 315, y)
                inset += 58 * smooth(1280, 1350, z) * smooth(582, 435, y)
        if y < -584:
            # The waist of the A-pillar carries the two hinge mounting plates.
            mount = smooth(415, 496, z) * smooth(883, 761, z)
            inset += (69 - 57 * mount) * smooth(-584, -675, y)
            inset += 19 * smooth(-593, -697, y) + 42 * smooth(-690, -805, y)
        return x - inset if x > 0 else x + inset, y, z

    return [[point(*v) for v in row] for row in rows]


def stampings(parts, moving, fixed, side, rear, three, paint, seal, trim):
    shoulder, flap, aperture, gasket, lining = [], [], [], [], []
    for p, q, n in cross_sections(rear, three):
        # The lower box section turns into a shallower channel above the waist.
        upper = smooth(862, 964, p.z)
        hinge = smooth(-0.51, -0.89, n.y) * smooth(421, 469, p.z) * smooth(834, 785, p.z)
        axis = PIN_REAR if rear else PIN_FRONT

        def point(v, depth=0, away=0):
            x, y, z = v + away * n
            return side * (x + depth), y, z

        def strip(v, coords):
            return [point(v, depth, offset) for depth, offset in coords]

        def pressing(t, inset, offset, x, y):
            v = p.lerp(q, t)
            a = Vector(point(v, inset, offset))
            return a.lerp(Vector((side * x, y, v.z)), hinge)

        shoulder.append(
            [
                point(p, 1.3, -1.7),
                point(p, 0, -0.8),
                point(p, -0.9, -1.1),
                pressing(0.12, -0.8, -0.4, 785, p.y + 7),
                pressing(0.23, -1.6, 0.6, 800.5, p.y + 23),
                pressing(0.42, -1.7, 1.2, 801, axis + 13),
                pressing(0.51, -1.5, 1.1, 791, axis + 14),
                pressing(0.69, -0.8, 1, 775, axis + 15),
                pressing(0.88, 0.7, 0, 735, axis + 14),
                point(q, 1, 1),
                point(q, 0, -1),
                point(q, -0.4, -5),
                point(q, 1, -9),
                point(q, 2, -13),
                point(q, 2, -19),
                point(q, 3, -23),
            ]
        )
        flap.append(
            strip(
                p.lerp(q, 0.26).lerp(Vector((792, p.y + 20, p.z)), hinge),
                [
                    (0.8, -1.5),
                    (-1.5, -1),
                    (-2.2, -0.4),
                    (-2.6, 0.9),
                    (-2.2, 2),
                    (-0.2, 3.8),
                    (1.6, 4.2),
                    (0.8, 2.4),
                ],
            )
        )
        # Static door reveal folds back below the body flange. At B, the
        # pillar carries both seals and closes the gap between the two rims.
        aperture.append(
            [
                point(p, -5, 2.8),
                point(p, -10, 3.7),
                point(p, -15, 3.5),
                pressing(0.32, -14, 4, 710 if rear else 663, p.y - 6),
                pressing(0.68, -14, 3, 695 if rear else 671, axis - 43),
                pressing(1, -12, 4, 696 if rear else 682, q.y - 18),
                point(q, -13, 2),
                point(q, -14, 0),
                point(q, -16, -2),
                point(q, -20, -2),
                point(q, -35, 0),
                point(q, -46, 3),
                point(q, -52, 6),
                point(q, -54, 9),
                point(q, -56, 17),
            ]
        )
        gasket.append(
            strip(
                q,
                [
                    (-13, 8),
                    (-12, 10),
                    (-9, 11),
                    (-5, 10),
                    (-3, 8),
                    (-2.4, 5),
                    (-3, 2),
                    (-5, 0),
                    (-8, -1),
                    (-10, 0),
                    (-13, 1),
                    (-14, -2),
                    (-17, -2),
                    (-18, 1),
                    (-17, 5),
                ],
            )
        )
        lining.append(
            strip(
                q,
                [
                    (-39, 2),
                    (-41, -1),
                    (-45, -2),
                    (-50, -2),
                    (-55, 0),
                    (-60, 4),
                    (-64, 11),
                    (-67, 23),
                    (-67, 29 + upper * 8),
                ],
            )
        )
    for name, rows, mat, wrap in [
        (moving + "InnerHem", shoulder, paint, False),
        (moving + "Lip", flap, seal, True),
        (fixed + "Reveal", relief(aperture, three, rear), paint, False),
        (fixed + "Seal", relief(gasket, three), seal, True),
        (fixed + "Trim", relief(lining, three), trim, False),
    ]:
        parts.append(surface(name, rows, mat, wrap=wrap, ring=True))


def build(parts, material):
    paint = next(o.data.materials[0] for o in parts if o.name.startswith("Five_Doors."))
    seal = material("ApertureEPDM", (0.005, 0.0055, 0.006), 0, 0.57)
    trim = material("PillarLining", (0.017, 0.018, 0.02), 0, 0.66)
    metal = material("LatchNickel", (0.33, 0.352, 0.361), 0.88, 0.27)
    result = []
    for door in parts:
        if door.name.startswith("Five_Doors."):
            result.append(window_returns.header(door, "L" if door.name.endswith("Left") else "R"))
    for side, letter in [(1, "L"), (-1, "R")]:
        for style, rear in [("Five", False), ("Five", True), ("Three", False)]:
            suffix = ("Rear" if rear else "Front") + "_" + letter + "_"
            moving = style + "_Door" + suffix
            fixed = style + "_Jamb" + suffix
            stampings(result, moving, fixed, side, rear, style == "Three", paint, seal, trim)
            hinges(result, moving, fixed, side, rear, paint, metal, seal)
            latch(result, moving, fixed, side, rear, style == "Three", metal, seal)
            if not rear:
                pillar(result, fixed, side, style == "Three", paint, trim)
    return result


def hinges(parts, moving, fixed, s, rear, paint, metal, rubber):
    # World hinge centre, shared with the viewer. Keep the knuckles coaxial.
    axis = PIN_REAR if rear else PIN_FRONT

    def add(name, rows, mat):
        parts.append(surface(name, rows, mat, wrap=True, cap=True))

    for height, label in ((509, "Lower"), (747, "Upper")):

        def circles(sections):
            return [
                [(s * (PIN_X + x * r), axis + y * r, height + z) for x, y in oval(16, 1)] for z, r in sections
            ]

        def bearing(prefix, tag, center, half):
            ring = [(-half, 5), (half, 5), (half, 7.3), (half - 0.9, 8), (1 - half, 8), (-half, 7.3)]
            rows = circles([(center + z, radius) for z, radius in ring])
            parts.append(surface(prefix + label + tag, rows, paint, wrap=True, ring=True))

        add(
            fixed + label + "Pin",
            circles([(-22, 4), (-21, 4.7), (21, 4.7), (22, 6), (23, 6), (23.6, 5)]),
            metal,
        )
        bearing(moving, "Bush", 0, 9)
        bearing(fixed, "Bottom", -15, 5)
        bearing(fixed, "Top", 15, 5)

        def plate(x, dy, z, half):
            return [(s * x, axis + dy + 3.2 * a, height + z + half * b) for a, b in oval(12, 0.47)]

        # Two ears, joined by a single bridge against the pillar.
        seat = -32 if rear else -9
        arms = [(6.3, 0, 3.4), (13, -1, 4), (38, -5, 4.3), (70, -9, 4.4), (88, seat, 4.7), (92, seat, 4.8)]
        for dz, tag in [(-15, "Lower"), (15, "Upper")]:
            add(fixed + label + "Fork" + tag, [plate(PIN_X - d, y, dz, w) for d, y, w in arms], paint)
        add(fixed + label + "Hinge", [plate(x, seat, 0, 20) for x in (710, 707, 689, 670)], paint)
        leaf = [(784, 1, 5.2), (780, 4, 6), (771, 9, 7), (762, 10, 8), (749, 13, 8)]
        add(moving + label + "Leaf", [plate(x, dy, 0, w) for x, dy, w in leaf], paint)
        for offset in (-13, 13):
            rows = [
                [(s * (701 + a * r), axis + seat + y, height + offset + b * r) for a, b in oval(6, 1)]
                for y, r in [(1, 5), (5, 6.1), (6, 5.6), (6, 2.4), (4, 2.2)]
            ]
            add(fixed + label + ("BoltA" if offset < 0 else "BoltB"), rows, metal)
    # The loom ends at the joint. There is deliberately no rigid mesh
    # bridging the moving door and pillar when the door swings out.
    for prefix, start, stop in [(fixed, -27, -2), (moving, -2, 20)]:
        rows = []
        for i in range(25):
            t = i / 24
            r = 11 + 1.8 * cos(i * tau / 4) + 2.2 * smooth(0.17, 0, min(t, 1 - t))
            x = 678 + 95 * t if prefix == fixed else 773 - 7 * t
            rows.append(
                [
                    (
                        s * (x + r * a * (0.48 if prefix == fixed else 1)),
                        axis + start + (stop - start) * t - r * a * (0.88 if prefix == fixed else 0),
                        625 + r * 1.26 * b,
                    )
                    for a, b in oval(12, 1)
                ]
            )
        add(prefix + "LoomGrommet", rows, rubber)


def latch(parts, moving, fixed, s, rear, three, metal, seal):
    # Striker and mouth follow the sloping C-pillar on the rear door.
    x, y, z = (756, 1057, 740) if rear else (745, 460 if three else 312, 710)
    tilt = 0.92 if rear else 0.012
    outward = Vector((-0.68, 0.735, -0.735 * tilt)).normalized()
    along = Vector((0.735, 0.68, 0))
    up = along.cross(outward).normalized()

    def point(dx, dy, dz):
        p = Vector((x, y, z)) + dx * outward + dy * along + dz * up
        return s * p.x, p.y, p.z

    def pad(tag, cx, cy, cz, width, height, sections, mat, power=0.51, steps=16):
        rows = [
            [
                point(cx + depth, cy + u * width * radius, cz + v * height * radius)
                for u, v in oval(steps, power)
            ]
            for depth, radius in sections
        ]
        parts.append(surface(tag, rows, mat, wrap=True, cap=True))

    pad(fixed + "StrikerPlate", 12, 0, 0, 14, 30, [(6, 0.73), (3, 1), (0, 1), (-1, 0.95)], metal)
    for k in (-1, 1):
        pad(
            fixed + ("StrikeBoltA" if k < 0 else "StrikeBoltB"),
            10,
            0,
            k * 21,
            5,
            5,
            [(-1, 1), (0.4, 1), (0.8, 0.87), (0.8, 0.47), (-0.2, 0.43)],
            seal,
            1,
            12,
        )
    guide = path(
        [(x + 14, 0, -12), (x + 1, 0, -12), (x - 3, 0, -9), (x - 3, 0, 9), (x + 1, 0, 12), (x + 14, 0, 12)],
        4,
        False,
    )
    rows = []
    for i, c in enumerate(guide):
        tangent = guide[min(i + 1, len(guide) - 1)] - guide[max(0, i - 1)]
        n = Vector((tangent.z, 0, -tangent.x)).normalized()
        rows.append([point(c.x - x + n.x * a * 3.4, b * 3.4, c.z + n.z * a * 3.4) for a, b in oval(10, 1)])
    parts.append(surface(fixed + "Striker", rows, metal, wrap=True, cap=True))
    pad(
        moving + "LatchWell", 3, 0, 0, 11.5, 23, [(-11, 0.93), (0, 1), (2, 0.92), (2, 0.78), (-2, 0.69)], seal
    )
    pad(moving + "Pawl", 3, 0, -3, 8.5, 8, [(-3, 0.97), (1, 1), (1.6, 0.89)], metal, 0.72)
    pad(moving + "Slot", 4, 0, 1, 12, 4, [(-4, 0.88), (1, 1), (1.2, 0.92)], seal, 0.75)
    for k in (-1, 1):
        pad(
            moving + ("LatchBoltA" if k < 0 else "LatchBoltB"),
            1,
            0,
            k * 32,
            5,
            5,
            [(-12, 1), (0, 1), (1, 0.8), (1, 0.44), (-1, 0.38)],
            metal,
            1,
            12,
        )
    if not rear:
        pad(moving + "Stop", 0, -36, -221, 8, 8, [(-10, 1), (1, 1), (3, 0.87), (5, 0.76)], seal, 1)


def pillar(parts, fixed, s, three, paint, trim):
    # B-pillar bridge, between the two frame returns. Both visible shoulder
    # seams stay under the weatherstrip. Resting sill trim joins the carpet.
    rows = []
    for z, center, x, half in [
        (293, 315, 709, 89),
        (335, 314, 704, 83),
        (400, 317, 706, 67),
        (506, 332, 706, 50),
        (720, 335, 706, 49),
        (855, 338, 705, 48),
        (902, 342, 705, 44),
        (952, 345, 693, 43),
        (1030, 351, 662, 44),
        (1112, 360, 625, 45),
        (1208, 371, 577, 45),
        (1285, 378, 531, 52),
        (1337, 385, 510, 70),
        (1365, 386, 501, 82),
    ]:
        center += 146 if three else 0
        rows.append([(s * (x - 26 + 24 * a), center + half * b, z) for a, b in oval(16, 0.49)])
    parts.append(surface(fixed + "Pillar", relief(rows, three), paint, wrap=True, cap=True))
    support = rows
    rows = []
    for row in support:
        center = sum(p[1] for p in row) / len(row)
        x = abs(row[0][0])
        reach = (row[4][1] - center) * 0.84
        rows.append([(s * (x - 56 + 10 * a), center + reach * b, row[0][2]) for a, b in oval(16, 0.41)])
    parts.append(surface(fixed + "PillarTrim", relief(rows, three), trim, wrap=True, cap=True))
    rows = []
    for y, z in [
        (-655, 354),
        (-604, 338),
        (-511, 331),
        (-220, 333),
        (71, 337),
        (234, 342),
        (409, 345),
        (639, 346),
        (805, 354),
        (876, 390),
    ]:
        lower = max(265, z - 107)
        rows.append(
            [
                (s * x, y, h)
                for x, h in [
                    (687, z - 23),
                    (678, z - 5),
                    (672, z),
                    (654, z + 1),
                    (646, z),
                    (632, z - 6),
                    (624, z - 20),
                    (623, lower),
                    (681, lower),
                ]
            ]
        )
    parts.append(surface(fixed + "Sill", relief(rows, three), trim, wrap=True, cap=True))
