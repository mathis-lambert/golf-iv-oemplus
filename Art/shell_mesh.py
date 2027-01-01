"""Rebuild contiguous shell islands from the triangulated donor, preserve panel seams."""

import bmesh
import exterior_handles
import rear_doors

PANELS = (
    "BumperBack.",
    "Bonnet.",
    "FrontWing.012",
    "Street_BumperUpper",
    "Street_RearUpper",
)
SIDES = ("_Doors.", "_QuarterAndRoof.")


def is_panel(name):
    return name.startswith(PANELS) or any(t in name for t in SIDES)


def rebuild(parts):
    for obj in parts:
        if not is_panel(obj.name):
            continue
        bm = bmesh.new()
        bm.from_mesh(obj.data)
        bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=0.000045)
        bmesh.ops.join_triangles(bm, faces=bm.faces[:], angle_face_threshold=0.52, angle_shape_threshold=0.75)
        # One real subdivision, pin the open mounting edges to retain mating lines.
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
        bm.normal_update()
        crease = bm.edges.layers.float.get("crease_edge") or bm.edges.layers.float.new("crease_edge")
        for edge in bm.edges:
            hard = edge.is_boundary or edge.calc_face_angle(0) > 0.62
            edge[crease] = 1.0 if hard else 0.0
            edge.smooth = not hard
        # Dampen small stamping ripples along the surface normal only.
        # Avoid shrinking apertures, wheel arches or any sharp feature.
        if obj.name.startswith(("Bonnet.", "FrontWing.")) or any(k in obj.name for k in SIDES):
            moves = []
            for v in bm.verts:
                if not v.is_manifold or any(
                    not e.smooth or e.calc_face_angle(0) > 0.21 for e in v.link_edges
                ):
                    continue
                average = sum((e.other_vert(v).co - v.co).dot(v.normal) for e in v.link_edges) / len(
                    v.link_edges
                )
                moves.append((v, v.normal * max(-0.0014, min(0.0014, 0.45 * average))))
            for v, d in moves:
                v.co += d
        bm.to_mesh(obj.data)
        bm.free()
        obj.data.update()
        for p in obj.data.polygons:
            p.use_smooth = True
        mod = obj.modifiers.new("Peau · subdivision", "SUBSURF")
        mod.levels = mod.render_levels = 1
        mod.boundary_smooth = "PRESERVE_CORNERS"
        mod.show_only_control_edges = False
        mod.use_limit_surface = True
        exterior_handles.pocket(obj)
        if obj.name.startswith("Five_QuarterAndRoof."):
            rear_doors.cut(obj, parts)
        elif obj.name.startswith("Five_Doors."):
            rear_doors.register_hem(obj, True)
