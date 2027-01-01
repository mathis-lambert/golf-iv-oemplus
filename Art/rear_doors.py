"""Cut the five-door pressings after subdivision, in the unscaled body frame."""

import bmesh
from mathutils import Vector
from mathutils.kdtree import KDTree
from mathutils.geometry import intersect_point_line
from coachwork import path
from side_glass import pillar
import window_returns

EDGE = [
    (0.234, 0.242),
    (0.74, 0.242),
    (0.842, 0.243),
    (0.872, 0.250),
    (0.89, 0.285),
    (0.901, 0.34),
    (0.916, 0.397),
    (0.937, 0.453),
    (0.966, 0.502),
    (1.00, 0.55),
    (1.044, 0.601),
    (1.098, 0.657),
    (1.158, 0.715),
    (1.192, 0.761),
    (1.211, 0.811),
    (1.218, 0.855),
    (1.216, 0.899),
    (1.206, 0.945),
    (1.186, 0.993),
    (1.139, 1.080),
    (1.087, 1.170),
    (1.039, 1.238),
    (1.007, 1.262),
    (0.953, 1.272),
    (0.817, 1.278),
    (0.651, 1.283),
    (0.484, 1.286),
    (0.385, 1.286),
    (0.232, 1.286),
]


def seam():
    return path(EDGE, 4, False)


def register_hem(panel, front):
    """Keep the gap constant after smoothing and around the curved lower return."""
    for v in panel.data.vertices:
        _, y, z = v.co * 1000
        if not 310 <= z <= 1282:
            continue
        target = pillar(z) + (-1.9 if front else 1.9)
        error = y - target
        if abs(error) > 12:
            continue
        # A folded return can have several layers. Move the extreme edge
        # to the datum without reversing any of the inner layers.
        inward = -error if front else error
        if inward < 1:
            v.co.y = (target + (-1 if front else 1) * (inward + 4) * 0.02) / 1000
        elif inward < 12:
            v.co.y = (target + (-1 if front else 1) * (inward - (12 - inward) * 0.9 / 11)) / 1000
    panel.data.update()


def distances(mesh):
    # Both sides follow the same section. Sign is negative inside the door.
    points = seam()
    tree = KDTree(len(points))
    for i, p in enumerate(points):
        tree.insert((p.x, p.y, 0), i)
    tree.balance()
    result = {}
    for vertex in mesh.verts:
        x, y, z = vertex.co
        if y < 0.18 or y > 1.42 or abs(x) < 0.39:
            result[vertex] = 0.19
            continue
        p = Vector((y, z))
        _, index, _ = tree.find((y, z, 0))
        nearest = float("inf")
        for i in range(max(0, index - 2), min(index + 2, len(points) - 1)):
            a, b = points[i : i + 2]
            _, t = intersect_point_line(p, a, b)
            delta = p - a.lerp(b, min(1.0, max(0.0, t)))
            if delta.length < nearest:
                nearest = delta.length
                result[vertex] = -nearest if (b - a).cross(p - a) > 0 else nearest
    return result


def cut(panel, parts):
    mesh = bmesh.new()
    mesh.from_mesh(panel.data)
    dist = distances(mesh)
    # Refine only where the curved gap crosses a long edge.
    edges = [e for e in mesh.edges if min(abs(dist[v]) for v in e.verts) < 0.08 and e.calc_length() > 0.012]
    bmesh.ops.subdivide_edges(mesh, edges=edges, cuts=3, use_grid_fill=True)
    original = mesh.verts.layers.float.new("original_x")
    dist = distances(mesh)
    crossed = [
        f
        for f in mesh.faces
        if min(dist[v] for v in f.verts) < 0.003 and max(dist[v] for v in f.verts) > -0.003
    ]
    bmesh.ops.triangulate(mesh, faces=crossed)
    # Bisect in a temporary coordinate. Blender interpolates the original X
    # onto the two cut edges, keeping the skin flush along the entire reveal.
    for v in mesh.verts:
        v[original] = v.co.x
        v.co.x = dist[v]
    for sign, suffix in [(1, "L"), (-1, "R"), (0, "")]:
        bm = mesh.copy()
        layer = bm.verts.layers.float["original_x"]
        bmesh.ops.bisect_plane(
            bm,
            geom=bm.verts[:] + bm.edges[:] + bm.faces[:],
            plane_co=((-0.00165 if sign else 0.00165), 0, 0),
            plane_no=(1, 0, 0),
            clear_outer=bool(sign),
            clear_inner=not sign,
            dist=0.000002,
        )
        # Fold the new stamped edge inward along the complete gap.
        edge = [
            e
            for e in bm.edges
            if e.is_boundary and all(abs(abs(v.co.x) - 0.00165) < 0.000003 for v in e.verts)
        ]
        for v in bm.verts:
            v.co.x = v[layer]
        bm.verts.layers.float.remove(layer)
        for e in edge:
            e.smooth = False
        folded = bmesh.ops.extrude_edge_only(bm, edges=edge)
        for v in folded["geom"]:
            if isinstance(v, bmesh.types.BMVert):
                v.co.x += -0.009 if v.co.x > 0 else 0.009
        obj = panel
        if sign:
            bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.co.x * sign < 0], context="VERTS")
            obj = panel.copy()
            obj.data = panel.data.copy()
            obj.name = "Five_DoorRear_" + suffix
            obj.data.name = obj.name
            panel.users_collection[0].objects.link(obj)
            parts.append(obj)
        bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
        bm.normal_update()
        bm.to_mesh(obj.data)
        if sign:
            register_hem(obj, False)
            window_returns.align(obj)
            window_returns.fair_shoulder(obj)
        obj.data.update()
        bm.free()
    mesh.free()
