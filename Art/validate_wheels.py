"""Run from the root with blender -b --factory-startup --python-exit-code 1 -P Art/validate_wheels.py."""

from math import hypot
from pathlib import Path
import sys

import bmesh
import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree

sys.path.insert(0, str(Path(__file__).parent))
import wheels
import variants


def close(actual, expected):
    assert abs(actual - expected) < 0.001, (actual, expected)


def topology(parts):
    done = set()
    for obj in parts:
        if obj.data in done:
            continue
        done.add(obj.data)
        mesh = bmesh.new()
        mesh.from_mesh(obj.data)
        assert not any(not e.is_manifold for e in mesh.edges), obj.name
        assert min(f.calc_area() for f in mesh.faces) > 1e-14, obj.name
        assert mesh.calc_volume(signed=True) > 0, obj.name
        if not obj.name.startswith(("Suspension_", "Brake_")):
            # Mechanical brackets contain multiple welded pieces. The wheel castings,
            # tread, logos, seat and dedicated spacer must each be self-intersection free.
            mesh.faces.ensure_lookup_table()
            tree = BVHTree.FromBMesh(mesh)
            assert all(
                set(mesh.faces[a].verts).intersection(mesh.faces[b].verts) for a, b in tree.overlap(tree)
            ), obj.name
        mesh.free()


def envelope(obj):
    return BVHTree.FromPolygons(
        [obj.matrix_world @ v.co for v in obj.data.vertices], [p.vertices[:] for p in obj.data.polygons]
    )


def check_fitment(look, spec, corner, track):
    sign = 1 if corner[1] == "L" else -1
    hub = track * 1000 + wheels.HUB_OFFSET
    rim = look[f"{spec.tag}_{corner}_Rim"]
    mount = look[f"{spec.tag}_{corner}_Mount"]
    shank = look[f"{spec.tag}_{corner}_Shank"]
    spacer = look[f"Spacer_{corner}_Plate"]
    close(sign * rim.location.x * 1000, hub - spec.et)
    close(sign * spacer.location.x * 1000, hub)
    close(min(v.co.x for v in spacer.data.vertices) * 1000, 0)
    close(max(v.co.x for v in spacer.data.vertices) * 1000, 10)
    for obj in (mount, shank):
        close((obj.matrix_world @ Vector((1, 0, 0)) - obj.location).x, sign)
        close(sign * obj.location.x * 1000, hub - spec.et + 58)
        close(max(v.co.x for v in obj.data.vertices) * 1000, 0)
        reach = 58 if obj == mount else 77
        length = -min(v.co.x for v in obj.data.vertices) * 1000
        close(length, reach - spec.et)
        for et in (20, spec.et, 55):
            for thickness in (0, 10, 25):
                shift = spec.et - et + thickness
                scale = (reach - et + (thickness if obj == shank else 0)) / (reach - spec.et)
                x = sign * obj.location.x * 1000 + shift - length * scale
                close(x, hub + (thickness if obj == mount else -19))
    for label, (width, ratio) in (("Tyre", spec.standard), ("TyreAlt", spec.alternative)):
        tyre = look[f"{spec.tag}_{corner}_{label}"]
        tread = look[tyre.name + "Shoulder"]
        close(max(v.co.x for v in tyre.data.vertices) * 2000, width)
        close(
            max(hypot(v.co.y, v.co.z) for v in tread.data.vertices) * 1000, spec.radius + width * ratio / 100
        )
        floor = min(v.co.z for v in tread.data.vertices) + tyre.location.z
        assert abs(floor) < 0.0008, (tread.name, floor)
        assert variants.visible(tyre.name) == (spec.tag == "Star" and label == "Tyre")
    assert not variants.visible(spacer.name)


def test_axles(look):
    for axle, (y, track) in enumerate(wheels.AXLES):
        for side in ("L", "R"):
            corner = ("F" if axle == 0 else "R") + side
            disc = look[f"Brake_{corner}_Disc"]
            close(disc.location.y, y)
            close(max(hypot(v.co.y, v.co.z) for v in disc.data.vertices) * 2000, 280 if axle == 0 else 230)
            close(disc.dimensions.x * 1000, 22 if axle == 0 else 9)
            for spec in wheels.STYLES:
                check_fitment(look, spec, corner, track)
        # Both sides use identical mesh data. Test clearances on the left at factory ET.
        fixed = [
            envelope(o)
            for o in look.values()
            if o.name.startswith((f"Brake_{corner[0]}L_", f"Suspension_{corner[0]}L_"))
        ]
        for spec in wheels.STYLES:
            for role in ("Casting", "Rim", "Tyre", "TyreAlt"):
                obj = look[f"{spec.tag}_{corner[0]}L_{role}"]
                tree = envelope(obj)
                assert not any(tree.overlap(o) for o in fixed), obj.name


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    parts = wheels.wheel_set(lambda name, *args: bpy.data.materials.new(name))
    bpy.context.view_layer.update()
    assert len({o.name for o in parts}) == len(parts)
    assert all("." not in o.name for o in parts)
    topology(parts)
    test_axles({o.name: o for o in parts})
    visible = [o for o in parts if variants.visible(o.name)]
    triangles = sum(len(o.data.loop_triangles) for o in visible)
    assert triangles < 220000
    print(f"{len(parts)} wheel nodes, {len(visible)} visible, {triangles} triangles in default assembly")


if __name__ == "__main__":
    main()
