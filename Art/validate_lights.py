"""Non-destructive checks on the packed workshop file in a background Blender process."""

import os
import sys

import bpy
import bmesh
from mathutils import Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from lighting_parts import set_lights, _DIFFUSERS, _principled

FRONT = ("Main", "Dipped", "FrontIndicator", "Fog", "Position", "Repeater")
REAR = ("Brake", "Tail", "Reverse", "RearIndicator")


def intensity(obj):
    m = obj.data.materials[0]
    gain = m.node_tree.nodes.get("Intensity")
    if gain:
        return gain.inputs[1].default_value
    return _principled(m).inputs["Emission Strength"].default_value


def check_glass(parts):
    """Test saved geometry in world space, including any intervening bodywork."""
    scene = bpy.context.scene
    depsgraph = bpy.context.evaluated_depsgraph_get()
    for side, sign in [("L", 1), ("R", -1)]:
        key = "OpticFront" + side + "_"
        mesh = bmesh.new()
        mesh.from_mesh(parts[key + "Cover"].data)
        assert all(e.is_contiguous for e in mesh.edges)
        assert mesh.calc_volume(signed=True) > 0
        mesh.free()
        for x, z, tag in [(0.455, 0.666, "Main"), (0.641, 0.678, "Dipped")]:
            p = Vector((x * sign, -2.13, z))
            hits = []
            for _ in range(24):
                hit, p, _, _, obj, _ = scene.ray_cast(depsgraph, p, (0, 1, 0))
                if not hit:
                    break
                hits.append((obj.name, p.y * 1000))
                if obj.name == key + tag + "_Bulb":
                    break
                p.y += 0.00015
            assert len(hits) >= 3 and all(n == key + "Cover" for n, _ in hits[:2]), hits
            assert hits[-1][0] == key + tag + "_Bulb" and all(n.startswith(key) for n, _ in hits), hits
            glass = hits[1][1] - hits[0][1]
            depth = hits[-1][1] - hits[0][1]
            assert 3.1 < glass < 3.6 and 80 < depth < 100, hits
            print(f"{key}{tag}: {glass:.2f} mm cover, {depth:.1f} mm to filament")


def check(parts):
    check_glass(parts)
    lamps = {f"OpticFront{s}_{name}" for s in "LR" for name in FRONT}
    lamps.update(f"OpticBack{s}_{name}" for s in "LR" for name in REAR)
    lamps.update(("OpticBackL_RearFog", "OpticCentre_Brake"))
    assert {n.removesuffix("_Bulb") for n in parts if n.endswith("_Bulb")} == lamps
    assert lamps <= set(parts)
    assert all(not obj.data.validate(verbose=True) for obj in parts.values())
    assert all(not obj.hide_render for obj in parts.values())
    assert all(
        not n.startswith(("Headlight_inner", "TailLightInner"))
        for n, obj in bpy.context.scene.objects.items()
        if obj.type == "MESH"
    )
    data = list(parts.values())
    for selected in sorted(lamps):
        set_lights(data, {selected})
        for name, obj in parts.items():
            block, tag = name.removesuffix("_Bulb").split("_", 1)
            circuit = block + "_" + _DIFFUSERS.get(tag, tag)
            assert (intensity(obj) > 0) == (circuit == selected), (selected, name)
    set_lights(data, set())
    assert all(intensity(obj) == 0 for obj in data)
    print(f"{len(lamps)} independent circuits verified across {len(parts)} optical meshes")


if __name__ == "__main__":
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "Atelier.blend")
    bpy.ops.wm.open_mainfile(filepath=path, load_ui=False, use_scripts=False)
    check({o.name: o for o in bpy.context.scene.objects if o.type == "MESH" and o.name.startswith("Optic")})
