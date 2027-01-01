"""Raised VW monograms. One crowned die in the plane of each mounting seat."""

from math import sin, cos, tau
from mathutils import Vector
from wheels import geometry

# Radius 50. The V and W meet the inner rolled edge and have a dark gap at the waist.
LETTERS = [
    [(-22.8, 37.2), (-14.6, 41.2), (0, 9.1), (14.6, 41.2), (22.8, 37.2), (4.9, 0.96), (-4.9, 0.96)],
    [
        (-40.2, 15.2),
        (-34.6, 26.8),
        (-16.7, -23.6),
        (-5.1, -0.96),
        (5.1, -0.96),
        (16.7, -23.6),
        (34.6, 26.8),
        (40.2, 15.2),
        (20.8, -37.4),
        (13.5, -40.5),
        (0, -13.6),
        (-13.5, -40.5),
        (-20.8, -37.4),
    ],
]


def make(tag, point, diameter, dark, chrome, count=96):
    """Each point is in metres relative to the centre of its backing plate."""
    scale = diameter / 100

    def p(x, z, h):
        return point(x * scale, z * scale, (h - 0.00136 * (x * x + z * z)) * scale)

    def spin(label, profile, mat):
        pts, faces = [], []
        for r, h in profile:
            pts += [p(r * cos(tau * i / count), r * sin(tau * i / count), h) for i in range(count)]
        for a in range(0, len(pts), count):
            b = (a + count) % len(pts)
            for i in range(count):
                j = (i + 1) % count
                faces.append((a + i, a + j, b + j, b + i))
        o = geometry(tag + label, pts, faces, mat)
        o.data.set_sharp_from_angle(angle=0.81)
        return o

    base = spin(
        "Ground",
        [
            (0.05, -6),
            (48, -5),
            (50, -3),
            (50, -0.5),
            (49.5, 0.2),
            (47.5, 0.6),
            (44, 0.6),
            (42, 0.1),
            (37, 0),
            (31, 0),
            (20, 0),
            (10, 0),
            (0.05, 0),
        ],
        dark,
    )
    rim = spin(
        "Rim",
        [
            (42.1, 0),
            (48.8, 0),
            (49.1, 1.8),
            (48.8, 2.7),
            (48, 3.3),
            (46.1, 3.65),
            (44.1, 3.6),
            (42.7, 3.3),
            (42.1, 2.7),
        ],
        chrome,
    )
    # Subdivide planar faces before pressing their crown. No texture, flat decal or font.
    import bmesh

    verts, faces = [], []
    for poly in LETTERS:
        start = len(verts)
        n = len(poly)
        verts.extend((x, z, h) for h in (-0.6, 3.32) for x, z in poly)
        for i in range(n):
            a = start + i
            b = start + (i + 1) % n
            faces.append((a, b, b + n, a + n))
        faces.extend([tuple(range(start, start + n)), tuple(range(start + n, start + 2 * n))])
    letters = geometry(tag + "Monogram", verts, faces, chrome, False)
    bm = bmesh.new()
    bm.from_mesh(letters.data)
    bmesh.ops.bevel(bm, geom=bm.edges[:] + bm.verts[:], offset=0.68, segments=3, affect="EDGES")
    bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4])
    bmesh.ops.subdivide_edges(
        bm, edges=[e for e in bm.edges if e.calc_length() > 9], cuts=3, use_grid_fill=True
    )
    for v in bm.verts:
        v.co = p(*v.co)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.normal_update()
    for e in bm.edges:
        e.smooth = e.calc_face_angle(0) < 0.42
    for f in bm.faces:
        f.smooth = True
    bm.to_mesh(letters.data)
    bm.free()
    letters.data.update()
    return [base, rim, letters]


def exterior(parts, rubber, chrome):
    for label, sign, y, z, rake, dia in [
        ("Badge2_front_", -1, -2.025, 0.596, 0.128, 0.105),
        ("Badge_back_", 1, 1.958, 0.815, 0.165, 0.108),
    ]:

        def point(x, v, h):
            return Vector((x, y + sign * (h * cos(rake) - v * sin(rake)), z + v * cos(rake) + h * sin(rake)))

        parts.extend(make(label, point, dia, rubber, chrome))
