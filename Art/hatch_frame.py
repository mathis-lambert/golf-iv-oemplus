"""Hatch perimeter. Outer stations follow the rear aperture in the donor shell.
Use the actual glass surface for the inner rebate, including the two corner radii.
"""
from math import cos, sin, pi
from mathutils import Vector
from sculpt import spline, smooth
from glazing import Screen
from coachwork import surface, oval

# Outer flange control points from roof centre, around the shoulder and down
# the C-pillar. Last two coordinates are the matching station on the glass.
STATIONS = (
    (0, 1455, 1314.2, 0, 502),
    (133, 1455, 1313.2, 137, 502),
    (266, 1455, 1309.4, 279, 502),
    (351.6, 1454.6, 1304.7, 384, 502),
    (421.8, 1452.7, 1298.4, 495, 502),
    (454.8, 1451.2, 1294, 562, 502),
    (465.9, 1450.85, 1292, 590, 502),
    (474.1, 1451.17, 1289.8, 606, 502),
    (480.57, 1452.44, 1287, 618, 502),
    (486.42, 1454.89, 1283.25, 626, 501),
    (492.61, 1458.68, 1278.25, 633, 498),
    (499.29, 1463.64, 1272.02, 639, 493),
    (506.38, 1469.51, 1264.7, 644, 487),
    (513.62, 1475.98, 1256.47, 647, 480),
    (520.75, 1482.73, 1247.59, 648, 472),
    (534.19, 1496.35, 1228.82, 648, 447),
    (546.9, 1510.09, 1208.81, 648, 416),
    (562.65, 1528.29, 1181.21, 648, 375),
    (587.04, 1558, 1135.45, 648, 311),
    (619.21, 1599.6, 1071.13, 648, 220),
    (652.2, 1646.56, 998.39, 648, 118),
    (668.2, 1671.3, 960.4, 648, 57),
    (675.4, 1682.2, 942, 648, 30),
    (677.0, 1685, 937.9, 647, 22),
    (678.8, 1687.8, 933.8, 644, 15),
    (680.6, 1690.6, 929.7, 639, 9),
    (682.4, 1693.3, 925.6, 633, 4),
    (684.2, 1696, 921.5, 626, 1),
    (686, 1698.8, 917.4, 618, 0),
)


def profiles(pane):
    table = [[] for _ in range(5)]
    t = 0.0
    prev = Vector(STATIONS[0][:3])
    for station in STATIONS:
        xyz = Vector(station[:3])
        t += (xyz - prev).length
        for c, v in zip(table, station):
            c.append((t, v))
        prev = xyz
    for i in range(161):
        x, y, z, u, v = (spline(c, i * t / 160) for c in table)
        # Clear the fixed roof lip by 4 mm. The cut direction rotates smoothly
        # through the shoulder. The inner edge stays beneath the rubber extrusion.
        angle = smooth(451, 528, x) * pi / 2
        outer = Vector((x - 3.65 * sin(angle), y + 4.1 * cos(angle) + 2.2 * sin(angle), z - 0.4))
        inner = pane.uv(Vector((u, v)))
        inner.y -= 3
        inner.z -= 1.8 * cos(angle)
        normal = Vector((0.79 * sin(angle), 0.18 + 0.41 * sin(angle), cos(angle) + 0.33 * sin(angle))).normalized()
        across = (outer - inner).normalized()
        yield inner, outer, normal, across


def section(a, b, normal, across, us):
    # The crown is continuous in the jamb direction. The final rows roll
    # beneath the body pressing, clear of the fixed roof.
    crown = (b - a).length * 0.049
    rim = [a.lerp(b, u) + normal * (4 * u * (1 - u) * crown) for u in us]
    for dist, depth in ((1.15, 0.58), (1.7, 2.2), (1.8, 5), (1.2, 13)):
        rim.append(b + across * dist - normal * depth)
    return rim


def surround(parts, paint, dark, us):
    pane = Screen(True)
    rows, seals = [], []
    for a, b, n, tangent in profiles(pane):
        rows.append(section(a, b, n, tangent, us))
        seals.append([b + tangent * (2 + 3.6 * x) + n * (4.4 * y - 6.4) for x, y in oval(12, 1)])
    def mirror(half):
        return [[Vector((-p.x, p.y, p.z)) for p in row] for row in half[:0:-1]] + half
    parts.append(surface("Tailgate_Seal", mirror(seals), dark, wrap=True, cap=True))
    return mirror(rows)
