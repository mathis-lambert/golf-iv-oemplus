"""Station curves for the flexible skin, seams and return surfaces of the fascia.
Coordinates in mm. Positive Y faces the cabin, positive X faces the driver's door.
"""

from math import exp, cos, pi
from mathutils import Vector


def smooth(a, b, x):
    t = min(1.0, max(0.0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


def spline(points, x):
    # Non-uniform Hermite spans, common tangent on both sides of each section.
    if x <= points[0][0]:
        return points[0][1]
    if x >= points[-1][0]:
        return points[-1][1]
    i = next(i for i in range(len(points) - 1) if points[i + 1][0] >= x)
    u, a = points[max(0, i - 1)]
    v, b = points[i]
    w, c = points[i + 1]
    z, d = points[min(len(points) - 1, i + 2)]
    t = (x - v) / (w - v)
    left = (c - a) * (w - v) / (w - u)
    right = (d - b) * (w - v) / (z - v)
    return (b * (1 + 2 * t) + left * t) * (1 - t) ** 2 + (c * (3 - 2 * t) - right * (1 - t)) * t * t


# Longitudinal stations across the moulded pad. The middle of the passenger
# panel is set back. Both flanks curl into the door shut lines.
PLAN = (
    (-686, 30),
    (-662, 37),
    (-616, 43),
    (-546, 39),
    (-454, 25),
    (-343, 12),
    (-263, 3),
    (-174, -2),
    (-106, 5),
    (0, 10),
    (102, 6),
    (187, 12),
    (324, 24),
    (448, 29),
    (520, 37),
    (595, 58),
    (632, 60),
    (665, 52),
    (686, 27),
)
ROLL = (
    (450, -61),
    (513, -33),
    (573, -18),
    (641, -3),
    (699, 3),
    (764, 0),
    (802, 1),
    (834, 0),
    (857, -4),
    (880, -12),
    (899, -24),
    (918, -37),
    (937, -45),
)
CAMBER = (
    (-690, -28),
    (-645, -11),
    (-524, -3),
    (-375, 1),
    (-229, 5),
    (-86, 10),
    (0, 10),
    (116, 10),
    (222, 19),
    (335, 27),
    (434, 22),
    (547, 8),
    (650, -1),
    (690, -19),
)


def skin(x, y, z):
    # The return fades into a common windscreen base. Every mating face
    # (including the controls) is located on these same section curves.
    depth = smooth(-837, -488, y)
    side = abs(x)
    wrap = spline(PLAN, x) * depth
    drop = spline(ROLL, z) * depth * 0.69
    if side < 177:
        drop *= smooth(82, 177, side)
    y += wrap + drop
    y += depth * 9 * exp(-(((x + 385) / 133) ** 2) - ((z - 660) / 74) ** 2)
    y -= depth * 6 * exp(-(((x + 280) / 148) ** 2) - ((z - 772) / 16) ** 2)
    z += spline(CAMBER, x) * smooth(595, 890, z) * (0.32 + 0.68 * depth)
    z -= smooth(135, 617, side) * smooth(720, 917, z) * 8
    return Vector((x * 0.001, y * 0.001, z * 0.001))


def fit(obj):
    m = obj.matrix_world.copy()
    inverse = m.inverted()
    for v in obj.data.vertices:
        x, y, z = m @ v.co * 1000
        # The airbag break runs diagonally into the crown. The glovebox
        # tapers into the footwell. Their edges are lifted off the parent skin.
        if obj.name.startswith(("Cabin_DashBag", "Cabin_DashEmboss", "Cabin_DashAirbag")):
            h = (z - 784) / 113
            x += 20 * h - 9 * h * h + 6 - 6 * h * (x + 323) / 188
            z += 3 * h**2 - 2 * abs((x + 323) / 193)
        if obj.name.startswith(("Cabin_DashGlove", "Cabin_DashPull", "Cabin_DashLock")):
            h = max(0, min(1, (756 - z) / 224))
            x += h**1.6 * (11 - 0.095 * (x + 354))
            z += 7 * h * ((x + 354) / 222) ** 2
        p = skin(x, y, z)
        if obj.name.startswith("Cabin_DashUpperSkin"):
            p.y -= (
                0.016
                * (1 - smooth(0.108, 0.116, abs(p.x)))
                * smooth(0.795, 0.80, p.z)
                * (1 - smooth(0.871, 0.876, p.z))
            )
            p.y -= (
                0.036 * smooth(0.104, 0.154, p.x) * (1 - smooth(0.485, 0.531, p.x)) * smooth(0.77, 0.793, p.z)
            )
            # Compress the carrier at the diagonal junction with the SRS panel.
            under = smooth(-120, -145, x) * smooth(-523, -501, x) * smooth(778, 786, z)
            p.y -= 0.008 * under * (1 - smooth(899, 910, z)) * smooth(-478, -441, y)
        # Glovebox and underlying carrier share a continuous concave return.
        if x < -106 and z < 773:
            knee = smooth(-107, -158, x) * (1 - smooth(-626, -690, x))
            reach = smooth(-690, -466, y)
            p.y -= 0.086 * (1 - smooth(461, 716, z)) * knee * reach
        if obj.name.startswith(
            ("Cabin_DashClusterCowl", "Cabin_DashBinnacle", "Cabin_DashVisor", "Cabin_DashColumnLip")
        ):
            p = Vector((0.001 * x, 0.001 * y, 0.001 * z))
        if obj.name.startswith("Cabin_DashUpperSkin"):
            # No skin behind the face of the insert or inside the recess.
            if 0.129 < p.x < 0.516 and p.z > 0.78:
                p.y = min(p.y, -0.422)

        v.co = inverse @ p
    obj.data.update()


def console_sides(c):
    # Continuous sculpted cheeks. Return the lower edge beneath the radio,
    # leaving a deep uncluttered opening for either DIN assembly.
    for side in (-1, 1):
        rows = []
        for i in range(49):
            t = i / 48
            z = 455 + 334 * t
            x = 111 + 11 * (1 - t) ** 4 + 8 * t**6
            face = -398 + 16 * (1 - t) ** 3 + 4 * t * t
            ring = [
                (-13, -184),
                (-10, -52),
                (-10, -19),
                (-9, -7),
                (-7, 0),
                (-3, 4),
                (1, 4.2),
                (5, 2.2),
                (8, -2),
                (10, -10),
                (12, -23),
                (16, -49),
                (28, -91),
                (35, -118),
                (39, -143),
                (38, -179),
            ]
            rows.append([(side * (x + dx) * 0.001, (face + dy) * 0.001, z * 0.001) for dx, dy in ring])
        c.surface("FasciaCheek", rows, c.dash, (side * 0.116, -0.42, 0.61))
        # Tapered walnut strip with an elliptical front and hidden returns.
        rows = []
        for i in range(57):
            u = i / 56
            x = 103.7 + 1.6 * cos(u * pi)
            z = 505 + 256 * u
            y = -395.7 + 2.7 * cos(u * pi)
            scale = 0.78 + 0.22 * smooth(0, 0.026, min(u, 1 - u))
            rows.append(
                [
                    ((x + scale * dx) * side * 0.001, (y + dy) * 0.001, z * 0.001)
                    for dx, dy in [
                        (-7, -12),
                        (-7, 4),
                        (-6.8, 6),
                        (-5, 7.3),
                        (-2, 7.8),
                        (2, 7.7),
                        (5.6, 7),
                        (7, 5.5),
                        (7.5, 2),
                        (7, -11),
                    ]
                ]
            )
        c.surface("InlayRail", rows, c.wood, (side * 0.104, -0.392, 0.63))
