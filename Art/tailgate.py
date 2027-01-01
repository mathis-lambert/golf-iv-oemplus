"""Outer hatch pressing, return flanges and pop handle. Dimensions in body mm."""

from math import sin, tau
import bmesh
from mathutils import Vector
from coachwork import surface, oval
import hatch_frame
from sculpt import spline, smooth
from glazing import Screen

# Z, Y at centre, X limit, Y there. The last two sections wrap around the lamps.
PRESSING = [
    (599, 1958, 406, 1951),
    (601, 1961, 426, 1951),
    (607, 1963, 442, 1950),
    (618, 1964, 457, 1949),
    (633, 1964, 465, 1948),
    (649, 1964, 469, 1948),
    (682, 1963, 473, 1947),
    (729, 1962, 474, 1947),
    (764, 1960, 475, 1944),
    (813, 1954, 476, 1939),
    (843, 1949, 479, 1934),
    (856, 1946, 484, 1930),
    (867, 1943, 491, 1926),
    (874, 1940, 499, 1922),
    (880, 1938, 512, 1916),
    (884, 1937, 530, 1908),
    (887, 1936, 560, 1896),
    (888, 1935.5, 606, 1874),
    (889, 1935, 646, 1841),
    (890, 1934.5, 675, 1796),
    (891, 1934, 693, 1725),
]
RADIUS = [
    (0, 0),
    (190, 1),
    (270, 3),
    (330, 5),
    (395, 8),
    (430, 11),
    (478, 16),
    (530, 28),
    (570, 39),
    (610, 59),
    (646, 94),
    (675, 138),
    (693, 209),
]


def lower(parts, paint, dark):
    """Continuous steel pressing from the handle to both sides of the rear light."""

    limits = [[(r[0], r[i]) for r in PRESSING] for i in [1, 2, 3]]
    grid = sorted(set([r[0] for r in PRESSING] + list(range(643, 850, 14))))
    rows = []
    # Dense sampling towards the edge where it rolls into the C pillar.
    n = 90
    u = [1.0 - (1 - i / n) ** 1.39 for i in range(n + 1)]
    params = [-f for f in reversed(u[1:])] + u
    # Resolve the return at the top corner of the lens in plan view.
    grid = sorted(set(grid + [887 + i / 8 for i in range(1, 32)] + [884.75, 885.5, 886.25, 881.5, 883]))
    for z in grid:
        y, w, ey = [spline(c, z) for c in limits]
        row = []
        for f in params:
            x = f * w
            crown = spline(RADIUS, abs(x))
            # At the shoulder the hem swings outward by over 180 mm in 11 mm
            # of height. Use one radial section across the entire turn so
            # fitting the return cannot introduce a horizontal ripple.
            crown += (1 - smooth(813, 868, z)) * (y - ey - spline(RADIUS, w)) * abs(f) ** 6
            pad = (1 - smooth(51, 62, ((z - 815) ** 2 + x * x) ** 0.5)) * 2.2
            well = (1 - smooth(0.74, 1.04, ((x / 86) ** 6 + ((z - 674) / 26) ** 6) ** (1 / 6))) * 3
            row.append((x, y - crown - pad - well, z))
        rows.append(row)
    pane = Screen(True)
    split = next(i for i, f in enumerate(u) if f * 693 > 606)
    width = n - split
    # Shared edge loops join the upper and lower pressings.
    us = [(f - u[split]) / (1 - u[split]) for f in u[split:]]
    surround = hatch_frame.surround(parts, paint, dark, us)
    line = rows[-1]
    ends = []
    for i, f in enumerate(params):
        if abs(i - n) <= split:
            x = f * 618 / u[split]
            pos = pane.point(x, 0)
            ends.append((pos.x, pos.y - 3, pos.z))
        else:
            side = 0 if i < n else -1
            ends.append(tuple(surround[side][abs(i - n) - split]))
    for j in range(1, 11):
        t = j / 10
        rows.append(
            [
                (x + (a - x) * t, y + (b - y) * t + 1.65 * sin(t * tau / 2), z + (c - z) * t)
                for (x, y, z), (a, b, c) in zip(line, ends)
            ]
        )
    for i, row in enumerate(rows):
        t = smooth(len(rows) - 11, len(rows) - 1, i)
        for sign in (-1, 1):
            start = Vector(row[-1] if sign > 0 else row[0])
            end = surround[-1 if sign > 0 else 0]
            hem = []
            for j, (x, y, z) in enumerate([(1, -1.6, -1.1), (1.3, -4, -1.7), (-2, -13, -2.1), (-2, -17, -2.1)]):
                v = end[width + 1 + j] - end[width]
                z *= smooth(599, 622, start.z)
                hem.append(start + Vector((x * sign, y, z)).lerp(v, t))
            if sign > 0:
                row.extend(hem)
            else:
                row[:0] = reversed(hem)
    bottom = rows[0]
    # Turn the sill under the centre panel only. Both end flanges have
    # already been folded along the side and meet at a shared corner.
    sill = [[(x, y - d, z - h) for x, y, z in bottom[4:-4]] for d, h in [(15, 2.7), (6, 2.4), (2, 1.2)]]
    rim = [row[4] for row in reversed(rows[1:])] + bottom[4:-4] + [row[-5] for row in rows[1:]]
    skin = surface("Tailgate_OuterSkin", rows, paint)
    stitch(skin, surround, width, len(rows[0]), sill)
    shoulder_normals(skin)
    parts.append(skin)
    parts.append(
        surface(
            "Tailgate_LowerSeal",
            lower_seal(rim),
            dark,
            wrap=True,
            cap=True,
        )
    )


def lower_seal(points):
    """Sweep a circular seal in the normal plane of the return, including the sill."""
    centre = [Vector((x, y - 11, z)) for x, y, z in points]
    for _ in range(3):
        centre = [centre[0]] + [
            a * 0.25 + b * 0.5 + c * 0.25 for a, b, c in zip(centre, centre[1:], centre[2:])
        ] + [centre[-1]]
    rim = []
    normal = Vector((0, 1, 0))
    for i, p in enumerate(centre):
        tangent = (centre[min(i + 1, len(centre) - 1)] - centre[max(i - 1, 0)]).normalized()
        lateral = tangent.cross(normal).normalized()
        normal = lateral.cross(tangent)
        rim.append([p + 3.65 * (u * lateral + v * normal) for u, v in oval(10, 1)])
    return rim


def shoulder_normals(skin):
    """Compute loop normals from the analytic pressing, not skewed cross-row diagonals."""
    mesh = skin.data
    limits = [(r[0], r[1]) for r in PRESSING] + [(893, 1932.7), (897, 1931)]
    normals = [v.vector.copy() for v in mesh.corner_normals]
    for i, loop in enumerate(mesh.loops):
        p = mesh.vertices[loop.vertex_index].co * 1000
        if not (867 < p.z < 892) or normals[i].y < 0.12:
            continue
        x = abs(p.x)
        dx = (spline(RADIUS, x + 1) - spline(RADIUS, x - 1)) * (1 if p.x > 0 else -1) / 2
        dz = (spline(limits, p.z - 1) - spline(limits, p.z + 1)) / 2
        normal = Vector((dx, 1, dz)).normalized()
        normals[i] = normals[i].lerp(normal, smooth(867, 883, p.z)).normalized()
    mesh.normals_split_custom_set(normals)


def stitch(skin, surround, width, stride, sill):
    """Reuse the two final partial rows of the lower pressing in the top frame."""
    bm = bmesh.new()
    bm.from_mesh(skin.data)
    bm.verts.ensure_lookup_table()
    last = len(bm.verts)
    left = [bm.verts[last - stride + j] for j in reversed(range(width + 5))]
    right = [bm.verts[last - width - 5 + j] for j in range(width + 5)]
    previous = [bm.verts[j] for j in range(4, stride - 4)]
    for row in reversed(sill):
        current = [bm.verts.new(Vector(p) * 0.001) for p in row]
        for j in range(len(previous) - 1):
            bm.faces.new((previous[j], previous[j + 1], current[j + 1], current[j]))
        previous = current
    previous = left
    for i, profile in enumerate(surround[1:], 2):
        current = right if i == len(surround) else [bm.verts.new(p * 0.001) for p in profile]
        for j in range(len(previous) - 1):
            bm.faces.new((previous[j], previous[j + 1], current[j + 1], current[j]))
        previous = current
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.normal_update()
    for f in bm.faces:
        f.smooth = True
    # Fair the shared corners along the surface normal only. The flange
    # and glass boundary remain tied to their measured stations.
    for _ in range(7):
        moves = []
        for v in bm.verts:
            if not (0.897 < v.co.z < 0.967 and 0.49 < abs(v.co.x) < 0.677 and v.is_manifold):
                continue
            if any(e.calc_face_angle(0) > 0.58 for e in v.link_edges):
                continue
            d = sum((e.other_vert(v).co - v.co).dot(v.normal) for e in v.link_edges) / len(v.link_edges)
            moves.append((v, v.normal * d * 0.6))
        for v, delta in moves:
            v.co += delta
        bm.normal_update()
    bm.to_mesh(skin.data)
    bm.free()
    skin.data.update()
    if sum(f.area * f.normal.y for f in skin.data.polygons) < 0:
        skin.data.flip_normals()
    skin.data.set_sharp_from_angle(angle=0.76)


def release(parts, material, rubber, chrome):
    grip = material("Tailgate_Satin", (0.011, 0.012, 0.014), 0.18, 0.33)
    deep = material("Tailgate_Undercut", (0.0016, 0.0017, 0.002), 0, 0.65)

    def mould(name, cx, z, w, h, profile, mat, power=0.36):
        rows = []
        for y, s in profile:
            rows.append(
                [
                    (cx + x * w * s, 1963 + y - 0.0017 * (x * w) ** 2, z + h * v * s)
                    for x, v in oval(48, power)
                ]
            )
        parts.append(surface("Tailgate_" + name, rows, mat, wrap=True, cap=True))

    mould("HandleFrame", 0, 673, 84, 21, [(-8, 0.9), (-2, 1), (2, 1), (3, 0.975), (4, 0.94)], rubber)
    mould("Bezel", 0, 673, 81, 19, [(2, 1), (6.1, 1), (7, 0.97), (7.7, 0.92)], grip)
    mould("Recess", 13, 672, 63, 14, [(4, 1), (8.3, 1), (8.7, 0.92)], deep)
    mould("Pull", 13, 679, 60, 6.6, [(8.4, 0.91), (10, 1), (14, 0.96), (15, 0.89)], grip)
    mould("Cylinder", -59, 673, 11, 11, [(4, 1.05), (8.6, 1), (9.3, 0.96)], deep, 1)
    mould("Lock", -59, 673, 8.5, 8.5, [(8, 1), (9.2, 1), (9.8, 0.93)], chrome, 1)
    mould("Keyway", -59, 673, 1.3, 6, [(9.5, 1), (10.1, 0.98)], deep)
