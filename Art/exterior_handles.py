"""Outer pulls, lock cylinders, gaskets and recesses on the painted panels."""

import bmesh
import bpy
from coachwork import surface, oval
from sculpt import smooth
import grip_well
from door_hardware import fair


def centers(five):
    return [(0.214, 0.731), (0.995, 0.760)] if five else [(0.337, 0.734)]


def pocket(obj):
    """Refine the skin locally before pressing the grip well into each door."""
    five = obj.name.startswith("Five_")
    rear = "_Quarter" in obj.name
    if not (five and rear or "_Doors" in obj.name):
        return
    y, z = centers(five)[int(rear)]
    graph = bpy.context.evaluated_depsgraph_get()
    mesh = bpy.data.meshes.new_from_object(obj.evaluated_get(graph))
    obj.modifiers.clear()
    obj.data = mesh
    bm = bmesh.new()
    bm.from_mesh(mesh)

    for sign in (-1, 1):
        grip_well.stamp(bm, y, z, sign)
    bm.normal_update()
    bm.to_mesh(mesh)
    bm.free()
    mesh.update()


def pull(parts, style, s, center, skin, paint, rubber):
    y, z = center
    start = skin(y - 0.079, z)
    end = skin(y + 0.079, z)
    name = style + "_Handle" + ("L" if s > 0 else "R") + ("Rear" if y > 0.8 else "Front")

    def point(u, v, d):
        rise = grip_well.SLOPE * u
        x = start + (end - start) * (u + 79) / 158
        return s * (1000 * x + d - 0.158 * (rise + v)), y * 1000 + u, z * 1000 + rise + v

    def add(label, rows, mat, wrap=False):
        parts.append(surface(name + label, rows, mat, wrap=True, ring=wrap, cap=not wrap))

    # Thin pressed gaskets. An oval heel tapers into the underside of the lever.
    for title, u, width, height in [("Toe", -73, 14.6, 11.6), ("Heel", 64, 23.8, 11.9)]:
        add(
            title,
            [
                [point(u + width * a * scale, height * b * scale, d) for a, b in oval(32, 0.65)]
                for d, scale in [(-2, 0.93), (-0.2, 1), (0.85, 1), (1.15, 0.97), (1.22, 0.89), (1.22, 0.65)]
            ],
            rubber,
        )

    profile = oval(32, 0.83)
    heel = oval(32, 0.42)

    def extrusion(label, stations):
        rows = []
        # The upper plane rolls over into a convex outer face. The undercut
        # only starts after the toe, and tucks back in below the lock housing.
        for u, inside, outside, h, center_h in fair(stations, 3):
            row = []
            # The outer face maintains its radius where the underside returns
            # to the mounting pads. The short feet almost cover both gaskets.
            radius = min(7.5, (outside - inside) / 2)
            shoulder = outside - radius
            pad = smooth(14, 2, inside)
            end = smooth(45, 54, u) * smooth(68, 59, u)
            for (a, b), (base_a, base_b) in zip(profile, heel):
                if a < 0:
                    a += (base_a - a) * pad
                    b += (base_b - b) * pad
                d = shoulder + (radius if a >= 0 else shoulder - inside) * a
                crown = 0.88 * (1 - b * b)
                q = u + end * (crown + 0.038 * (d - 9))
                row.append(point(q, 0.94 * h * b + center_h, d))
            rows.append(row)
        add(label, rows, paint)

    extrusion(
        "Lever",
        [
            (-86.9, 1, 3.2, 1.8, 0),
            (-86.1, 0.7, 7.1, 4.7, 0),
            (-84, 0.6, 11.6, 8.3, 0),
            (-80, 0.5, 15.9, 10.7, 0),
            (-73, 0.5, 19.9, 12.1, 0),
            (-66, 0.5, 22.4, 12.1, 0),
            (-61, 0.7, 23.8, 11.9, 0),
            (-58, 2.8, 24.5, 11.8, 0),
            (-56, 7.2, 24.9, 11.7, 0),
            (-53, 10.5, 25.5, 11.6, 0),
            (-44, 13.4, 27.1, 11.45, 0),
            (-26, 15.7, 29.1, 11.3, -0.1),
            (-6, 16.3, 29.8, 11.3, -0.2),
            (14, 15.7, 29.2, 11.5, -0.25),
            (30, 13.5, 27.8, 11.8, -0.2),
            (36, 11.2, 27.1, 12, -0.1),
            (39, 7.4, 26.8, 12.1, -0.05),
            (42, 2.3, 26.3, 12.25, 0),
            (45, 0.8, 25.9, 12.35, 0),
            (51, 0.65, 24.9, 12.45, 0),
            (55.5, 0.6, 24.1, 12.45, 0),
            (56.2, 0.7, 23.87, 12.32, 0),
            (56.8, 1, 23.45, 12.04, 0),
        ],
    )
    extrusion(
        "Cap",
        [
            (57.3, 0.9, 23.35, 12.01, 0),
            (57.8, 0.65, 23.64, 12.32, 0),
            (58.5, 0.5, 23.63, 12.45, 0),
            (64, 0.5, 22.8, 12.45, 0),
            (71, 0.5, 21.3, 12.38, 0),
            (77, 0.55, 19.35, 11.94, 0),
            (81, 0.6, 16.94, 10.86, 0),
            (84, 0.75, 13.45, 8.75, 0),
            (86.1, 1.1, 8.5, 5.84, 0),
            (86.8, 1.6, 4, 2.7, 0),
        ],
    )
    if s > 0 and y < 0.8:
        barrel(point, add, rubber)


def barrel(point, add, rubber):
    nickel = bpy.data.materials.get("LockNickel")
    if not nickel:
        nickel = bpy.data.materials["Chrome"].copy()
        nickel.name = "LockNickel"
        metal = next(node for node in nickel.node_tree.nodes if node.type == "BSDF_PRINCIPLED")
        metal.inputs["Roughness"].default_value = 0.34
        metal.inputs["Base Color"].default_value = (0.32, 0.306, 0.285, 1)

    def at(u, v, d):
        return point(71 + u, v, d - 0.24 * u)

    def turn(label, profile, mat):
        add(label, [[at(r * a, r * b, d) for a, b in oval(44, 1)] for r, d in profile], mat, True)

    turn("Seal", [(7, 17), (8.42, 16), (8.42, 20), (8.18, 21.5), (7.7, 21.8), (7.35, 21.65), (7, 21)], rubber)
    turn(
        "Barrel",
        [
            (6.6, 19),
            (7.6, 18),
            (7.6, 21.5),
            (7.4, 22.07),
            (7.07, 22.45),
            (6.68, 22.59),
            (6.5, 22.52),
            (6.5, 21),
        ],
        nickel,
    )
    # A recessed shutter, shadow line and profiled keyway rather than a black decal.
    turn("Bezel", [(6.38, 21), (6.38, 22.39), (6.18, 22.48), (5.85, 22.55), (5.85, 21)], rubber)
    ring = oval(44, 1)
    add(
        "Shutter",
        [
            [at(6.26 * a, 6.26 * b, 22.42) for a, b in ring],
            [at(5.1 * a, 5.1 * b, 22.59) for a, b in ring],
            [at(1.42 * a, 4.59 * b, 22.66) for a, b in oval(44, 0.22)],
            [at(0.93 * a, 4.24 * b, 22.44) for a, b in oval(44, 0.22)],
            [at(0.90 * a, 4.18 * b, 21.76) for a, b in oval(44, 0.22)],
        ],
        nickel,
        True,
    )
    add("KeySlot", [[at(0.99 * a, 4.27 * b, d) for a, b in oval(24, 0.27)] for d in (21.34, 22.03)], rubber)
