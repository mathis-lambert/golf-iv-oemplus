"""Check the closed rig and sweep the six doors in an assembled Blender scene.

From repository root, run blender -b --factory-startup --disable-autoexec
--python-exit-code 1 -P Art/validate_doors.py [-- path/to/assembled.blend].
The saved scene is only read. No transforms or keyframes are changed.
"""

from math import radians
from pathlib import Path
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree


SEAL = "ApertureEPDM"  # soft joint that closes the slot behind the edge of the next panel


def tree(objects, transform=Matrix.Identity(4), seal=None):
    """Every face, or with 'seal' only the soft joint (True) or only the sheet (False)."""

    def wanted(obj, face):
        slots = obj.material_slots
        soft = bool(slots) and slots[face.material_index].name.startswith(SEAL)
        return seal is None or soft == seal

    points, faces = [], []
    for obj in objects:
        start = len(points)
        matrix = transform @ obj.matrix_world
        points.extend(matrix @ v.co for v in obj.data.vertices)
        faces.extend(tuple(start + i for i in p.vertices) for p in obj.data.polygons if wanted(obj, p))
    assert faces
    return BVHTree.FromPolygons(points, faces)


def check_pocket(skin, rear, five):
    """Check that the dense pressing has no free or non-manifold edge."""
    y, z = (0.995, 0.760) if rear else ((0.214, 0.731) if five else (0.337, 0.734))
    mesh = bmesh.new()
    mesh.from_mesh(skin.data)
    pocket = [
        v for v in mesh.verts if abs(v.co.x) > 0.74 and abs(v.co.y - y) < 0.092 and abs(v.co.z - z) < 0.057
    ]
    assert len(pocket) > 1000, skin.name
    assert all(v.is_manifold for v in pocket), skin.name
    mesh.free()


def check(look, style, row, side):
    rear, five = row == "Rear", style == "Five"
    hand = "Left" if side == "L" else "Right"
    sign = 1 if hand == "Left" else -1
    card = "Cabin_Door" + hand + row if five else f"Three_Card{row}_{side}_"
    moving = f"{style}_Door{row}_{side}_"
    fixed = f"{style}_Jamb{row}_{side}_"
    skin = (
        look[f"Five_DoorRear_{side}"]
        if rear
        else next(o for k, o in look.items() if k.startswith(style + "_Doors.") and k.endswith(hand))
    )
    check_pocket(skin, rear, five)
    pivot = skin.parent
    axis = Vector((0.790 * sign, 0.405 if rear else -0.675, 0.586))
    assert (pivot.matrix_world.translation - axis).length < 1e-5, pivot.name
    assert abs(pivot.rotation_euler.z) < 1e-5, pivot.name
    for part in ("Shell", "LockPin", "LockCollar", "Release", "Grille"):
        assert look[card + part].parent == pivot, card + part
    assert look[f"{style}_Windows{row}_{side}_Pane"].parent == pivot
    assert look[f"{style}_Handle{side}{row}Lever"].parent == pivot
    if not five:
        assert look[f"Three_CardRear_{side}_Shell"].parent != pivot
        assert look[f"Three_WindowsRear_{side}_Pane"].parent != pivot
    if hand == "Left" and not rear:
        assert sum(k.startswith(card + "Rocker") and k[-1].isdigit() for k in look) == (4 if five else 2)
    for level in ("Lower", "Upper"):
        pin = look[fixed + level + "Pin"]
        bush = look[moving + level + "Bush"]
        assert pin.parent != pivot and bush.parent == pivot
        for obj in (pin, bush):
            center = obj.matrix_world @ (sum(map(Vector, obj.bound_box), Vector()) / 8)
            assert (center.xy - axis.xy).length < 1e-5, obj.name

    # Check the whole trim, including switch caps, legends and grille openings.
    panels = [o for k, o in look.items() if k.startswith(card)]
    jambs = [o for k, o in look.items() if k.startswith(style + "_Jamb") and f"_{side}_" in k]
    cabin = [
        o
        for k, o in look.items()
        if k.startswith(("Cabin_Dash", "Cabin_Seat", "Cabin_RearSeat", "Cabin_Carpet", "Cabin_Floor"))
    ]
    if five:
        jambs.append(look[f"Five_TrimPillar_{side}"])
    trim_fixed = tree(jambs + cabin)
    # Latches contact their strikers, boots overlap near closure and the
    # donor's bottom return touches the rocker. Check hinge hardware against
    # the moving sheet separately from the full cabin-to-card test above.
    rigid = [
        o
        for o in jambs
        if o.name.endswith(("Sill", "PillarTrim", "Seal", "Trim"))
        or o.name.startswith("Five_TrimPillar_")
        or o.name.startswith((fixed + "Lower", fixed + "Upper"))
    ]
    sheet_fixed = tree(rigid + [look["Cabin_DashUpperSkin"]])
    sheet = [skin, look[moving + "InnerHem"], look[moving + "Lip"]]
    sheet += [o for k, o in look.items() if k.startswith((moving + "Lower", moving + "Upper"))]
    assert all(o.parent == pivot for o in sheet)
    neighbor = next(
        o
        for k, o in look.items()
        if k.startswith("Five_Doors." if rear else "FrontWing.012") and k.endswith(hand)
    )
    adjacent, joint = tree([neighbor], seal=False), tree([neighbor], seal=True)
    angles = [0, 1, 3, 6, 9, 13, 18, 24, 32, 40, 47, 53, 58] + ([] if rear else [63])
    rub = 0
    for angle in angles:
        rotate = (
            Matrix.Translation(axis)
            @ Matrix.Rotation(radians(-sign * angle), 4, "Z")
            @ Matrix.Translation(-axis)
        )
        key = (skin.name, angle)
        assert not tree(panels, rotate).overlap(trim_fixed), ("card", *key)
        assert not tree(sheet, rotate).overlap(sheet_fixed), ("hinge", *key)
        assert not tree([skin], rotate, seal=False).overlap(adjacent), ("adjacent skin", *key)
        # Out of sight, the joint rubs against the next panel as the door leaves it. It must then come free.
        if tree([skin], rotate, seal=True).overlap(adjacent) or tree([skin], rotate, seal=False).overlap(joint):
            rub = angle
    assert rub <= (18 if rear else 6), ("joint", skin.name, rub)
    print("OK", skin.name, len(panels), "trim meshes,", len(angles), "positions, joint free after", rub, "degrees", flush=True)


if __name__ == "__main__":
    path = sys.argv[sys.argv.index("--") + 1] if "--" in sys.argv else "Art/Atelier.blend"
    bpy.ops.wm.open_mainfile(filepath=str(Path(path).resolve()), load_ui=False, use_scripts=False)
    bpy.context.view_layer.update()
    look = {o.name: o for o in bpy.context.scene.objects if o.type == "MESH"}
    assert not any(name.startswith("Five_Shut_") for name in look)
    for side in ("L", "R"):
        for style, row in (("Five", "Front"), ("Five", "Rear"), ("Three", "Front")):
            check(look, style, row, side)
