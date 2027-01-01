"""Mk IV door rub strips, rear door aperture, bumper trim and handles."""

import bmesh
import exterior_handles
from coachwork import path as fair_path
import bumper
import rear
from mathutils import Vector
from wheels import geometry


def remove_original_strips(obj):
    # The strips on the donor doors are islands in the paint mesh.
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=0.00006)
    seen = set()
    remove = []
    for v in bm.verts:
        if v in seen:
            continue
        island = set()
        todo = [v]
        while todo:
            u = todo.pop()
            if u in island:
                continue
            island.add(u)
            todo.extend(e.other_vert(u) for e in u.link_edges)
        seen.update(island)
        if all(0.46 < u.co.z < 0.54 for u in island):
            remove.extend(island)
    assert len(remove) > 100, obj.name
    bmesh.ops.delete(bm, geom=remove, context="VERTS")
    bm.to_mesh(obj.data)
    bm.free()
    obj.data.update()


def skin(name, sections, mat):
    points, faces = [], []
    n = len(sections[0])
    for ring in sections:
        start = len(points)
        points += ring
        if start:
            for j in range(n):
                b = start + (j + 1) % n
                a = start + j
                faces.append((a, b, b - n, a - n))
    faces.extend([tuple(reversed(range(n))), tuple(range(start, start + n))])
    obj = geometry(name, points, faces, mat)
    obj.data.set_sharp_from_angle(angle=0.64)
    obj.data.polygons[-1].use_smooth = False
    obj.data.polygons[-2].use_smooth = False
    return obj


def door_trim(parts, mat, paint):
    for style in ["Three", "Five"]:
        panels = [o for o in parts if o.name.startswith((style + "_Quarter", style + "_Doors"))]

        def surface(y, z):
            hits = [o.ray_cast((1.12, y, z), (-1, 0, 0)) for o in panels]
            return max(
                [p.x for ok, p, n, i in hits if ok] or [0.787 if z < 0.7 else 0.777 - (z - 0.76) * 0.255]
            )

        for s in (-1, 1):
            # Slight waist rise, rolled outer lip and soft tapered end returns.
            spans = [(-0.784, 0.329), (0.335, 0.939)] if style == "Five" else [(-0.784, 0.474), (0.48, 0.91)]
            profile = [
                (-5, -15),
                (1, -15.5),
                (4, -15.1),
                (7.7, -13.6),
                (9.4, -12),
                (10.3, -9.6),
                (10.6, -5),
                (10.7, 4),
                (10.3, 9),
                (9.2, 12.1),
                (7.2, 13.8),
                (4, 14.8),
                (1, 15),
                (-5, 15),
            ]
            tips = [(0, 0.42), (0.001, 0.61), (0.003, 0.815), (0.006, 0.928), (0.011, 0.986), (0.019, 1)]
            for a, b in spans:
                sections = []
                for y, scale in (
                    [(a + d, k) for d, k in tips]
                    + [
                        (a + (b - a) * i / 30, 1)
                        for i in range(1, 30)
                        if a + 0.019 < a + (b - a) * i / 30 < b - 0.019
                    ]
                    + [(b - d, k) for d, k in reversed(tips)]
                ):
                    z = 0.486 + (0.037 if style == "Five" else 0.012) * (y - 0.33)
                    x = min(0.79, surface(y, z))
                    sections.append(
                        [(s * (x + 0.001 * dx * scale), y, z + 0.001 * dz * scale) for dx, dz in profile]
                    )
                parts.append(skin(style + "Strip_Door", sections, mat))
            for center in exterior_handles.centers(style == "Five"):
                exterior_handles.pull(parts, style, s, center, surface, paint, mat)


def fascia(parts, rubber, paint, metal):
    # Sections measured on the curved bumper skin. Side returns end before the wheel openings.
    front = [
        (0, 2.063),
        (0.15, 2.06),
        (0.25, 2.056),
        (0.35, 2.049),
        (0.4, 2.043),
        (0.45, 2.034),
        (0.5, 2.022),
        (0.55, 2.006),
        (0.6, 1.987),
        (0.65, 1.965),
        (0.7, 1.936),
        (0.75, 1.893),
        (0.772, 1.855),
        (0.787, 1.798),
        (0.794, 1.741),
        (0.798, 1.68),
        (0.804, 1.619),
        (0.808, 1.592),
    ]
    back = [
        (0.27, 2.067),
        (0.35, 2.066),
        (0.4, 2.063),
        (0.45, 2.059),
        (0.5, 2.05),
        (0.55, 2.036),
        (0.6, 2.019),
        (0.65, 1.998),
        (0.7, 1.968),
        (0.75, 1.914),
        (0.776, 1.866),
        (0.794, 1.793),
        (0.801, 1.721),
        (0.805, 1.661),
        (0.81, 1.61),
    ]

    def band(outline, orient, z, h, depth, name, mat):
        sections = []
        # Short return sections at both ends roll back towards the bumper.
        points = fair_path(outline, 4, False)
        if abs(points[0].x) > 0.12:
            points[1:1] = [points[0].lerp(points[1], t) for t in [0.10, 0.27, 0.54]]
        if abs(points[-1].x) > 0.12:
            points[-1:-1] = [points[-1].lerp(points[-2], t) for t in [0.54, 0.27, 0.10]]
        for i, (x, y) in enumerate(points):
            a = points[max(0, i - 1)]
            b = points[min(i + 1, len(points) - 1)]
            d = Vector((a[1] - b[1], b[0] - a[0])).normalized()
            dist = min(i, len(points) - 1 - i)
            factor = [0.55, 0.72, 0.87, 0.96, 1][min(4, dist)] if abs(x) > 0.12 else 1
            shape = [
                (-0.84, -1),
                (0.02, -1),
                (0.39, -0.97),
                (0.72, -0.9),
                (0.91, -0.80),
                (0.97, -0.66),
                (1, -0.38),
                (1, 0.40),
                (0.98, 0.65),
                (0.93, 0.79),
                (0.76, 0.91),
                (0.52, 0.97),
                (0.14, 1),
                (-0.84, 1),
            ]
            sections.append(
                [
                    (
                        x + d.x * u * depth * factor,
                        orient * (y + d.y * u * depth * factor),
                        z + v * h * 0.5 * factor,
                    )
                    for u, v in shape
                ]
            )
        parts.append(skin(name, sections, mat))

    for sign in (-1, 1):
        for points, orient, z, h in [(front, -1, 0.456, 0.059), (back, 1, 0.504, 0.057)]:
            outline = [(x * sign, y) for x, y in points]
            if sign < 0:
                outline.reverse()
            band(outline, orient, z, h, 0.012, "Street_Protector", rubber)
    bumper.build(parts, rubber, paint, metal)
    rear.build(parts, rubber, paint)
