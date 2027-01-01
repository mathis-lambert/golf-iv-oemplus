"""Chassis pivots and removable panels. All coordinates in metres."""

import bpy
import bmesh
from mathutils import Matrix, Vector


def split_pairs(parts):
    # The donor has a single object for both doors, another for both mirrors, etc.
    for obj in parts[:]:
        tag = obj.name
        if not (
            tag.startswith(("WingMirror", "FrontWing."))
            or tag.startswith(("Five_", "Three_"))
            and any(k in tag for k in ("_Doors", "_Window"))
        ):
            continue
        coords = [v.co.x for v in obj.data.vertices]
        if min(coords) > -0.12 or max(coords) < 0.12 or min(abs(x) for x in coords) < 0.1:
            continue
        right = obj.copy()
        right.data = obj.data.copy()
        obj.users_collection[0].objects.link(right)
        parts.append(right)
        for side, sign, o in [("Left", 1, obj), ("Right", -1, right)]:
            o.name = tag + "_" + side
            bm = bmesh.new()
            bm.from_mesh(o.data)
            bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.co.x * sign < 0], context="VERTS")
            bm.to_mesh(o.data)
            bm.free()
            o.data.update()


def map_uv(parts):
    # Physical planar coordinates for fabrics and laminated trim in the viewer.
    for o in parts:
        if not o.data.materials or o.data.uv_layers:
            continue
        if not o.data.materials[0].name.startswith(("Cabin_DoorWood", "Cabin_Jacquard")):
            continue
        uv = o.data.uv_layers.new(name="st")
        for face in o.data.polygons:
            axis = max(range(3), key=lambda i: abs(face.normal[i]))
            for ix in face.loop_indices:
                p = o.data.vertices[o.data.loops[ix].vertex_index].co
                uv.data[ix].uv = (p[1 if axis == 0 else 0] * 5, p[1 if axis == 2 else 2] * 5)


def door_axis(obj):
    """Same hinge axes and fixed quarter panels as DoorRig.swift."""
    name = obj.name
    if not name.startswith(("Cabin_Door", "WingMirror_", "ThreeStrip_", "FiveStrip_")):
        if not name.startswith(("Three_", "Five_")) or not any(
            key in name for key in ("_Door", "_Card", "_Handle", "_Windows")
        ):
            return None
    center = obj.matrix_world @ (sum((Vector(c) for c in obj.bound_box), Vector()) / 8)
    rear = center.y > 0.38 if "Strip_" in name else "Rear" in name
    if rear and name.startswith("Three"):
        return None
    label = ("Porte arrière " if rear else "Porte avant ") + ("gauche" if center.x > 0 else "droite")
    return label, (0.790 if center.x > 0 else -0.790, 0.405 if rear else -0.675, 0.586)


def organize(parts):
    """Call after USD export. Editable rest pose and separate local axes in the .blend."""
    root = bpy.data.collections.new("Golf IV · 1J")
    bpy.context.scene.collection.children.link(root)
    groups = {}

    def joint(label, p=(0, 0, 0), parent=None):
        if label not in groups:
            layer = bpy.data.collections.new(label)
            (parent or root).children.link(layer)
            pivot = bpy.data.objects.new(label, None)
            pivot.location = p
            pivot.empty_display_size = 0.055
            pivot.empty_display_type = "ARROWS"
            layer.objects.link(pivot)
            groups[label] = layer, pivot
        return groups[label]

    for obj in parts:
        n = obj.name
        tokens = n.split("_")
        hinge = door_axis(obj)
        if hinge:
            group = joint(*hinge)
        elif tokens[0] in ("Six", "Star", "Mesh", "Aristo"):
            group = joint("Roue · " + tokens[1], obj.location)
        elif tokens[0] in ("Suspension", "Brake", "Spacer"):
            # Coil seats and caliper stay fixed when the rim is turned or moved.
            label = {"Brake": "Frein", "Suspension": "Suspension", "Spacer": "Cale"}[tokens[0]]
            group = joint(label + " · " + tokens[1], obj.location)
        elif n.startswith("Cabin_Wheel"):
            group = joint("Direction", (0.343, -0.193, 0.767))
        elif n.startswith(("Cabin_SeatLeft", "Cabin_SeatRight")):
            left = n.startswith("Cabin_SeatLeft")
            group = joint(
                "Siège " + ("conducteur" if left else "passager"), (0.343 if left else -0.343, 0.36, 0.465)
            )
        elif n.startswith("Cabin_"):
            label = next(
                (
                    k
                    for k in (
                        "Cluster",
                        "Dash",
                        "Gamma",
                        "Radio",
                        "Climatronic",
                        "Manual",
                        "Shifter",
                        "Pedal",
                        "Rear",
                        "Mirror",
                    )
                    if tokens[1].startswith(k)
                ),
                "Intérieur",
            )
            group = joint(label)
        elif n.startswith("Optic") and not n.startswith("OpticCentre"):
            group = joint(tokens[0])
        elif n.startswith(("Three", "Five", "Street", "Sport")):
            group = joint(tokens[0])
        elif n.startswith("Bonnet"):
            group = joint("Capot", (0, -0.88, 0.946))
        elif n.startswith(("Tailgate", "WindscreenRear", "WiperRear", "Badge_back", "OpticCentre")):
            group = joint("Hayon", (0, 1.58, 1.389))
        else:
            group = joint("Carrosserie")
        layer, pivot = group
        for collection in list(obj.users_collection):
            collection.objects.unlink(obj)
        layer.objects.link(obj)
        if obj.parent is None:
            obj.parent = pivot
            obj.matrix_parent_inverse = Matrix.Translation(-pivot.location)
    bpy.context.view_layer.update()
