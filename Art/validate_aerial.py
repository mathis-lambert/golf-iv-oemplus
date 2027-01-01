"""Verify roof contact and both antenna assemblies in the finished Blender model."""

from pathlib import Path

import bmesh
import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree


def solid(obj):
    mesh = bmesh.new()
    mesh.from_mesh(obj.data)
    mesh.transform(obj.matrix_world)
    mesh.faces.ensure_lookup_table()
    assert all(e.is_contiguous for e in mesh.edges), obj.name
    assert min(f.calc_area() for f in mesh.faces) > 1e-14, obj.name
    assert mesh.calc_volume(signed=True) > 0, obj.name
    tree = BVHTree.FromBMesh(mesh)
    assert all(set(mesh.faces[a].verts).intersection(mesh.faces[b].verts) for a, b in tree.overlap(tree)), (
        obj.name
    )
    mesh.free()
    return tree


def footprint(roof, gasket):
    skin = roof.evaluated_get(bpy.context.evaluated_depsgraph_get())
    surface = BVHTree.FromPolygons(
        [skin.matrix_world @ v.co for v in skin.data.vertices],
        [p.vertices[:] for p in skin.data.polygons],
    )
    # Each station has 48 samples, beginning with the lower skirt. Cast vertically
    # at its perimeter and again at the exposed crown of the moulded seal.
    for row, sign in ((0, -1), (8, 1)):
        clearance = []
        for i in range(48):
            point = gasket.matrix_world @ gasket.data.vertices[row * 48 + i].co
            hit = surface.ray_cast(point + Vector((0, 0, 0.02)), Vector((0, 0, -1)))[0]
            assert hit is not None, (roof.name, i)
            clearance.append(sign * 1000 * (point.z - hit.z))
        assert 0.1 < min(clearance) <= max(clearance) < 11, (roof.name, row, clearance)
        print(f"{roof.name} gasket row {row}: {min(clearance):.2f}–{max(clearance):.2f} mm")


def check(objects):
    parts = {obj.name: obj for obj in objects if obj.name.startswith("Aerial")}
    assert len(parts) == 7
    trees = {key: solid(obj) for key, obj in parts.items()}
    for key, obj in parts.items():
        assert obj.hide_render == key.startswith("AerialShort"), key
    for a, b in (
        ("Aerial_Gasket", "Aerial_Foot"),
        ("Aerial_Foot", "Aerial_Socket"),
        ("Aerial_Socket", "AerialLong_Boot"),
        ("AerialLong_Boot", "AerialLong_Mast"),
        ("AerialLong_Mast", "AerialLong_Helix"),
        ("Aerial_Socket", "AerialShort_Stub"),
    ):
        assert trees[a].overlap(trees[b]), (a, b)

    for prefix, length in (("AerialLong", 410), ("AerialShort", 99.2)):
        points = [
            obj.matrix_world @ v.co
            for name, obj in parts.items()
            if name.startswith(prefix)
            for v in obj.data.vertices
        ]
        for axis, expected in ((Vector((1, 0, 0)), 16), (Vector((0, 0.544639, 0.838671)), length)):
            projection = [1000 * point.dot(axis) for point in points]
            assert abs(max(projection) - min(projection) - expected) < 0.01, (prefix, expected)

    for prefix in ("Five", "Three"):
        roof = next(obj for obj in objects if obj.name.startswith(prefix + "_QuarterAndRoof"))
        footprint(roof, parts["Aerial_Gasket"])
    print("Both roof stampings and both aerials verified")


if __name__ == "__main__":
    bpy.ops.wm.open_mainfile(
        filepath=str(Path(__file__).with_name("Atelier.blend").resolve()), load_ui=False, use_scripts=False
    )
    check(bpy.context.scene.objects)
