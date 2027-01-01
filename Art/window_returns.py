"""Outer window returns and the fixed cant rail above the front door."""

import bmesh
from sculpt import smooth, spline
from side_glass import pillar, width
from mathutils import Vector


# Door shut below the rain channel. Its aft tangent and depth match the
# leading end of rear_doors.EDGE at Y=385. All distances in donor mm.
HEADER = [
    (-796, 897),
    (-740, 921),
    (-663, 965),
    (-556, 1034),
    (-431, 1118),
    (-326, 1184),
    (-248, 1223),
    (-166, 1252),
    (-75, 1268),
    (23, 1277),
    (132, 1282),
    (284, 1285.6),
    (385, 1286),
]


def header(door, letter):
    """Split the folded roof rail from the door, retaining the original curvature."""
    rail = door.copy()
    rail.data = door.data.copy()
    rail.name = rail.data.name = "Five_JambFront_" + letter + "_Header"
    door.users_collection[0].objects.link(rail)
    for obj, moving in ((door, True), (rail, False)):
        mesh = bmesh.new()
        mesh.from_mesh(obj.data)
        height = mesh.verts.layers.float.new("rail_z")
        for v in mesh.verts:
            v[height] = v.co.z
            v.co.z -= 0.001 * spline(HEADER, 1000 * v.co.y)
        bmesh.ops.bisect_plane(
            mesh,
            geom=mesh.verts[:] + mesh.edges[:] + mesh.faces[:],
            plane_co=(0, 0, -0.00165 if moving else 0.00165),
            plane_no=(0, 0, 1),
            clear_outer=moving,
            clear_inner=not moving,
            dist=0.000002,
        )
        cut = [
            e
            for e in mesh.edges
            if e.is_boundary and all(abs(abs(v.co.z) - 0.00165) < 0.000003 for v in e.verts)
        ]
        for v in mesh.verts:
            v.co.z = v[height]
            if not moving:
                # The flange originally turned in at the edge of the long door.
                # Carry the fixed outer surface onto the continuous roof instead.
                _, y, z = v.co * 1000
                blend = smooth(314, 377, y)
                reach = 12 + 6 * smooth(1293, 1311, z) - 5 * smooth(1316, 1322, z)
                v.co.y += 0.001 * reach * blend
        mesh.verts.layers.float.remove(height)
        for e in cut:
            e.smooth = False
        fold = bmesh.ops.extrude_edge_only(mesh, edges=cut)
        for v in fold["geom"]:
            if isinstance(v, bmesh.types.BMVert):
                v.co.x += -0.009 if v.co.x > 0 else 0.009
        bmesh.ops.delete(mesh, geom=[v for v in mesh.verts if not v.link_faces], context="VERTS")
        mesh.normal_update()
        mesh.to_mesh(obj.data)
        mesh.free()
        obj.data.update()
    return rail


def align(panel):
    # The donor crease ends 24 mm aft of the new quarter-light tangent.
    # Roll the complete return inboard, including its buried layers.
    for v in panel.data.vertices:
        x, y, z = v.co * 1000
        if not (966 < y < 1206 and 805 < z < 1148):
            continue
        rear_edge = 1197 - 0.45 * max(0, z - 937)
        dy = smooth(1010, 1166, y) * smooth(rear_edge, rear_edge - 19, y)
        dz = smooth(805, 904, z) * smooth(1080, 915, z)
        yy = y - 24 * dy * dz
        zz = z - 11 * dy * dz
        xx = abs(x) + width(yy, zz, True) - width(y, z, True)
        v.co = (0.001 * xx if x > 0 else -0.001 * xx, 0.001 * yy, 0.001 * zz)
    panel.data.update()

# Cross sections at the foot of the B-pillar in unscaled millimetres (Z, |X|).
SHOULDER = [
    (744, 775.9), (790, 767.96), (820, 761.43), (840, 756.27), (860, 750.50),
    (880, 743.65), (902, 735.92), (926, 726.84), (948, 717.7), (990, 699.48), (1032, 680.2),
]


def shoulder_width(y, z):
    slope = smooth(785, 863, z) * 0.015 - 0.027 * smooth(874, 952, z)
    return spline(SHOULDER, z) + slope * (y - pillar(z) - 19)


def fair_shoulder(panel):
    """Continue the outer pressing to the rubber. Keep the inner flange and the shut in place."""
    mesh = panel.data
    weights = {}
    for v in mesh.vertices:
        x, y, z = v.co * 1000
        if not (775 < z < 990 and 339 < y < 478):
            continue
        target = shoulder_width(y, z)
        weight = (
            smooth(775, 835, z) * smooth(990, 913, z)
            * smooth(470, 394, y) * smooth(2.6, 9, y - pillar(z))
            * smooth(6, 1.3, abs(abs(x) - target))
        )
        if weight > 0:
            weights[v.index] = weight
            v.co.x = (1 if x > 0 else -1) * 0.001 * ((1 - weight) * abs(x) + weight * target)
    mesh.update()
    # Very short triangles at the corner used to carry the folded flange normal onto the skin.
    normals = [n.vector.copy() for n in mesh.corner_normals]
    for i, loop in enumerate(mesh.loops):
        if loop.vertex_index not in weights:
            continue
        x, y, z = mesh.vertices[loop.vertex_index].co * 1000
        dy = (shoulder_width(y - 1, z) - shoulder_width(y + 1, z)) * 0.5
        dz = (shoulder_width(y, z - 1) - shoulder_width(y, z + 1)) * 0.5
        normal = Vector((1 if x > 0 else -1, dy, dz)).normalized()
        weight = weights[loop.vertex_index] * smooth(0.28, 0.65, normals[i].dot(normal))
        normals[i] = normals[i].lerp(normal, weight).normalized()
    mesh.normals_split_custom_set(normals)
