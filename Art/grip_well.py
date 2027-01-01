"""Form a pressed hand recess directly in the door skin, in donor coordinates."""

import bmesh
import numpy as np
from mathutils import Vector
from mathutils.geometry import delaunay_2d_cdt
from coachwork import oval

# Horizontal and vertical radii measured as proportions of the handle.
# Grip, lock and pressing have the same slight rise towards the rear.
WIDTH, HEIGHT, OFFSET, SLOPE = 54, 35, -10.5, 0.037

# Distance from centre and stamping depth. The dish flattens at its centre
# and rolls over a narrow shoulder, tangent to the surrounding door.
DISH = [
    (1.11, 0),
    (1.055, 0),
    (1.025, -0.02),
    (1.005, -0.12),
    (0.984, -0.39),
    (0.963, -0.83),
    (0.938, -1.55),
    (0.906, -2.72),
    (0.864, -4.6),
    (0.811, -6.86),
    (0.752, -8.97),
    (0.682, -10.73),
    (0.60, -12.02),
    (0.50, -12.92),
    (0.39, -13.46),
    (0.27, -13.73),
    (0.14, -13.86),
]


def coordinates(v, y, z):
    u = v.co.y * 1000 - y
    return (u - OFFSET) / WIDTH, (v.co.z * 1000 - z - SLOPE * u) / HEIGHT


def boundary(mesh, discard):
    """Remove only the pocket and return its connected outline in order."""
    neighbors = {e.other_vert(v) for v in discard for e in v.link_edges} - discard
    bmesh.ops.delete(mesh, geom=list(discard), context="VERTS")
    edges = [e for v in neighbors if v.is_valid for e in v.link_edges if e.is_boundary]
    if not edges:
        raise ValueError("Missing boundary at the door handle recess")
    edge = min(edges, key=lambda e: e.index)
    loop = [edge.verts[0]]
    seen = {loop[0]}
    while True:
        other = edge.other_vert(loop[-1])
        if other == loop[0]:
            return loop
        if other in seen:
            raise ValueError("Self-intersection at the door handle recess")
        seen.add(other)
        loop.append(other)
        following = [e for e in other.link_edges if e != edge and e.is_boundary]
        if len(following) != 1:
            raise ValueError("Open or branching edge at the door handle recess")
        edge = following[0]


def stamp(mesh, y, z, sign):
    y, z = y * 1000, z * 1000
    local = {}
    for vertex in mesh.verts:
        x, u, v = vertex.co * 1000
        if sign * x < 735 or abs(u - y) > 160 or abs(v - z) > 96:
            continue
        a, b = coordinates(vertex, y, z)
        if a * a + b * b < 2.05**2:
            local[vertex] = a, b
    if not local:
        return

    # Fit the undented skin once. Sampling the old triangulation under every
    # ring imprints its long edges in the clear-coat reflections.
    def terms(a, b):
        return 1, a, b, a * a, a * b, b * b

    samples = np.asarray([terms(a, b) for a, b in local.values()])
    depths = np.asarray([vertex.co.x * 1000 for vertex in local])
    fit = np.linalg.lstsq(samples, depths, rcond=None)[0]
    # Discard outliers from the turned-in edge near the B-pillar.
    keep = np.abs(samples @ fit - depths) < 0.42
    if keep.sum() >= 10:
        fit = np.linalg.lstsq(samples[keep], depths[keep], rcond=None)[0]
    discard = {v for v, (a, b) in local.items() if a * a + b * b < 1.36**2}
    outer = boundary(mesh, discard)

    def point(a, b, depth):
        x = terms(a, b) @ fit + sign * depth
        u = a * WIDTH + OFFSET
        return mesh.verts.new((x * 0.001, (y + u) * 0.001, (z + b * HEIGHT + SLOPE * u) * 0.001))

    def face(verts):
        panel = mesh.faces.new(verts)
        panel.normal_update()
        if panel.normal.x * sign < 0:
            panel.normal_flip()
        panel.smooth = True

    # Uniformly spaced rings keep the bevel continuous under grazing light.
    profile = oval(88, 0.96)
    rings = [[point(a * r, b * r, d) for a, b in profile] for r, d in DISH]
    for row, inner in zip(rings, rings[1:]):
        for i in range(len(row)):
            face((row[i - 1], row[i], inner[i], inner[i - 1]))
    center = point(0, 0, -13.9)
    for i, v in enumerate(rings[-1]):
        face((rings[-1][i - 1], v, center))

    # Constrained Delaunay is confined to the flat return between the dense
    # outer ring and the original sparse mesh. Reuse the same boundary vertices.
    verts = outer + rings[0]
    points = [Vector(coordinates(v, y, z)) for v in verts]
    loops = [list(range(len(outer))), list(range(len(outer), len(verts)))]
    # Mode 2 keeps only the annulus, irrespective of loop winding on either side.
    _, _, triangles, indices, _, _ = delaunay_2d_cdt(points, [], loops, 2, 0.000001)
    if len(triangles) != len(verts):
        raise ValueError("Non-simple boundary at the door handle recess")
    for tri in triangles:
        face([verts[indices[j][0]] for j in tri])
