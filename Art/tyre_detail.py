"""Section-built tyres and embossed sidewall markings. Dimensions in millimetres."""

from math import cos, sin, tau, pi
import bpy
import bmesh
from wheels import HEIGHT
from wheel_mesh import Mesh


def section(spec, width, radius):
    """From the tread centre across the gutter and sidewall to the inside of the carcass."""
    r, w = spec.radius, spec.seat
    half = width / 2
    arc = radius - r
    return [
        (radius - 7, 0),
        (radius - 8.15, 0.42 * half),
        (radius - 8.3, 0.52 * half),
        (radius - 9, 0.74 * half),
        (radius - 15, 0.85 * half),
        (radius - 22, 0.906 * half),
        (radius - 27, 0.94 * half),
        (radius - 28, 0.944 * half),
        (radius - 29, 0.938 * half),
        (radius - 30, 0.952 * half),
        (radius - 0.39 * arc, 0.986 * half),
        (radius - 0.49 * arc, half),
        (radius - 0.57 * arc, 0.998 * half),
        (radius - 0.65 * arc, half - 0.9),
        (r + 24, min(w + 13, half - 1)),
        (r + 22, w + 11),
        (r + 21, w + 11.5),
        (r + 16.5, w + 8),
        (r + 15.5, w + 0.8),
        (r, w - 0.6),
        (r - 1.3, w - 17),
        (r + 5, w - 20),
        (r + 23, w - 4),
        (radius - 44, half - 12),
        (radius - 21, half - 24),
        (radius - 16, half - 49),
    ]


def point(x, r, a, radius):
    """Slightly loaded contact patch at static ride height."""
    y, z = r * sin(a), r * cos(a)
    h = HEIGHT * 1000
    if z < 10 - h:
        z = -h + (radius + z) * 10 / (10 + radius - h)
    return x, y, z


def sidewall(name, profile, radius, mat):
    mesh = Mesh()
    section = profile + [(r, -x) for r, x in reversed(profile[1:])]
    mesh.loft([mesh.ring(point(x, r, tau * j / 80, radius) for j in range(80)) for r, x in section])
    return mesh.object(name, mat, 45)


def shoulders(name, width, radius, mat):
    mesh = Mesh()
    # Four circumferential grooves, three lanes of slanted tread blocks. The
    # outlines vary across the width, with staggered sipes across each lane.
    for lane in (-1, 0, 1):
        for i in range(60):
            a = tau * (i + lane * 0.23) / 60
            loops = []
            for side in (-1, 1):
                x = (lane * 0.325 + side * 0.124) * width * 0.5
                d = 1.5 * (lane + 0.35 * side) ** 2 / 1.82 if lane else 0
                loops.append(
                    mesh.ring(
                        point(x + side * dx, radius - h - d, a + b + 0.021 * side, radius)
                        for b, h, dx in ((0, 8, 1.3), (0.003, 0, 0), (0.098, 0, 0), (0.101, 8, 1.3))
                    )
                )
            mesh.loft(loops, caps=True)
    for sign in (-1, 1):
        for i in range(66):
            a = tau * (i + (0.35 if sign > 0 else 0)) / 66
            loops = []
            for x, h, skew in (
                (0.527, 1.8, 0),
                (0.715, 2.7, 0.008),
                (0.81, 5, 0.018),
                (0.884, 12, 0.028),
                (0.936, 27, 0.032),
            ):
                loops.append(
                    mesh.ring(
                        point(sign * width * x * 0.5, radius - h - d, a + skew + b, radius)
                        for b, d in ((0, 8), (0.004, 0.8), (0.008, 0), (0.081, 0), (0.085, 0.8), (0.089, 8))
                    )
                )
            mesh.loft(loops, caps=True)
    return mesh.object(name + "Shoulder", mat, 46)


def label(name, spec, size, profile, mat):
    # Project each line onto the actual sidewall profile, including the radial curvature.
    mesh = Mesh()

    def surface(r):
        for (r1, x1), (r2, x2) in zip(profile, profile[1:]):
            if r1 >= r >= r2:
                return x1 + (r - r1) * (x2 - x1) / (r2 - r1)
        raise ValueError(f"No tyre surface at {r}")

    curve = bpy.data.curves.new("Raised lettering", "FONT")
    curve.align_x = curve.align_y = "CENTER"
    curve.resolution_u = 2
    curve.extrude = 0.61
    obj = bpy.data.objects.new("Sidewall", curve)
    bpy.context.collection.objects.link(obj)
    center = spec.radius + size[0] * size[1] * 0.005
    for a, text, height in (
        (0, f"{size[0]}/{size[1]} R{spec.inches}", 24),
        (pi, "RADIAL   TUBELESS", 16),
        (1.6, "OUTSIDE", 12),
    ):
        curve.body = text
        curve.size = height
        curve.space_character = 1.13
        depsgraph = bpy.context.evaluated_depsgraph_get()
        evaluated = obj.evaluated_get(depsgraph)
        data = evaluated.to_mesh()
        first = len(mesh.vertices)

        def project(u, h, d):
            r = center + h
            return point(surface(r) + d, r, a + u / center, r)

        mesh.ring(project(*v.co) for v in data.vertices)
        mesh.faces.extend(tuple(first + i for i in p.vertices) for p in data.polygons)
        evaluated.to_mesh_clear()
    bpy.data.objects.remove(obj, do_unlink=True)
    bpy.data.curves.remove(curve)
    obj = mesh.object(name + "Label", mat, 35)
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=0.000001)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.to_mesh(obj.data)
    bm.free()
    return obj


def build(name, spec, size, rubber, lettering):
    width, ratio = size
    radius = spec.radius + width * ratio / 100
    profile = section(spec, width, radius)
    return [
        sidewall(name, profile, radius, rubber),
        shoulders(name, width, radius, rubber),
        label(name, spec, size, profile, lettering),
    ]
