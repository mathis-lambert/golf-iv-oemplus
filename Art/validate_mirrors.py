"""Blender check for the closed housings, mirror clearances and common pivots."""

from pathlib import Path
import sys
import bmesh
import bpy
from mathutils import Matrix
from mathutils.bvhtree import BVHTree

sys.path.insert(0, str(Path(__file__).parent))
import articulation
import wing_mirrors


def check_mesh(obj):
    mesh = bmesh.new()
    mesh.from_mesh(obj.data)
    mesh.faces.ensure_lookup_table()
    assert all(e.is_manifold for e in mesh.edges), obj.name
    assert min(f.calc_area() for f in mesh.faces) > 1e-14, obj.name
    tree = BVHTree.FromBMesh(mesh)
    assert all(set(mesh.faces[a].verts).intersection(mesh.faces[b].verts) for a, b in tree.overlap(tree)), (
        obj.name
    )
    mesh.free()
    return tree


def check_side(objs, mirror):
    label = mirror.label
    door = "gauche" if mirror.sign > 0 else "droite"
    sail = "WingMirror_L_" if mirror.sign > 0 else "WingMirror_R_"
    parts = {o.name.split("_")[-1]: o for o in objs if o.name.startswith((label, sail))}
    trees = {name: check_mesh(o) for name, o in parts.items()}
    for o in parts.values():
        pivot = articulation.door_axis(o)
        assert pivot and pivot[0] == "Porte avant " + door, o.name
    for a, b in (
        ("Sail", "Seal"),
        ("Sail", "Support"),
        ("Support", "PivotGasket"),
        ("PivotGasket", "Arm"),
        ("Arm", "Base"),
        ("Base", "Seam"),
        ("Seam", "Cap"),
        ("Cap", "Bridge"),
        ("Cap", "InnerLip"),
        ("InnerLip", "Backing"),
        ("Backing", "Glass"),
    ):
        assert trees[a].overlap(trees[b]), (label, a, b)
    for k in ("Base", "InnerLip", "Cap", "Seam", "Bridge", "Arm", "Support", "Sail", "Seal"):
        assert not trees[k].overlap(trees["Glass"]), (label, k)
    for axis, expected in enumerate((mirror.w, mirror.h)):
        coords = [p[axis] for p, n in mirror.outline]
        assert abs(max(coords) - min(coords) - expected) < 0.01


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    objects = wing_mirrors.build(
        lambda name, *args: bpy.data.materials.new(name),
        bpy.data.materials.new("Paint"),
        bpy.data.materials.new("Rubber"),
    )
    for obj in objects:
        obj.matrix_world = Matrix.Translation((0, 0, 0.048)) @ Matrix.Diagonal((1.029, 1, 1.03, 1))
    bpy.context.view_layer.update()
    for sign in (-1, 1):
        check_side(objects, wing_mirrors.Mirror(sign))
    print(f"{len(objects)} mirror nodes, two front-door pivots, all contacts verified")


if __name__ == "__main__":
    main()
