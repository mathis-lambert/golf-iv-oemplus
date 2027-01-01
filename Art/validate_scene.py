"""Reopen packed Blender deliverables and check mesh relationships in the saved files."""

import os
import sys
import bpy
import bmesh


def door_limits(door):
    """Horizontal scanlines of the actual cut, in the unscaled body frame."""
    bounds = {}
    # The black joint reaches behind the next panel: the cut is the edge of the sheet.
    sheet = [i for i, m in enumerate(door.data.materials) if not m.name.startswith("ApertureEPDM")]
    painted = {k for f in door.data.polygons if f.material_index in sheet for k in f.edge_keys}
    for edge in door.data.edges:
        if edge.key not in painted:
            continue
        a, b = [door.data.vertices[i].co * 1000 for i in edge.vertices]
        if a.z > b.z:
            a, b = b, a
        if b.z == a.z:
            continue
        for z in range(int(a.z) + 1, int(b.z) + 1):
            y = a.y + (z - a.z) * (b.y - a.y) / (b.z - a.z)
            lo, hi = bounds.get(z, (y, y))
            bounds[z] = min(lo, y), max(hi, y)
    return bounds


def check_doors(objects):
    """Work on the saved meshes, with no dependency on the construction curves."""
    for suffix in ("L", "R"):
        door = objects["Five_DoorRear_" + suffix]
        bm = bmesh.new()
        bm.from_mesh(door.data)
        assert all(1 <= len(e.link_faces) <= 2 for e in bm.edges), door.name
        # A continuous stamped part, including the frame, with no detached islands.
        unvisited = set(bm.verts)
        pending = [unvisited.pop()]
        for v in pending:
            for edge in v.link_edges:
                w = edge.other_vert(v)
                if w in unvisited:
                    pending.append(w)
                    unvisited.remove(w)
        assert not unvisited, (door.name, len(unvisited))
        bm.free()
        bounds = door_limits(door)
        side = "Left" if suffix == "L" else "Right"
        leading = next(o for o in objects if o.name.startswith("Five_Doors.") and o.name.endswith(side))
        front_limits = door_limits(leading)
        gap = []
        for z in range(890, 1241):
            a, b = front_limits[z][1], bounds[z][0]
            gap.append(b - a)
            # refine_body.py opens 3.8 mm and rolls the rear door's edge under, 1.7 mm further back.
            assert abs((a + b) / 2 - 338.82 - 0.107 * (z - 850)) < 0.15, (side, z, a, b)
        assert 5.4 < min(gap) <= max(gap) < 5.75, (side, min(gap), max(gap))
        print(f"{side}: B-pillar gap {min(gap):.3f} to {max(gap):.3f} mm across {len(gap)} sections")
        clearance = float("inf")
        front = "Five_WindowsFront_" + suffix
        rear = "Five_WindowsRear_" + suffix
        for name in (front, rear):
            for tag in ("Channel", "Blade", "Reveal", "Pane"):
                assert not objects[name + "_" + tag].data.validate(verbose=True), name
            # Use the visible outer edge, not the flange concealed behind the body.
            runs = list(objects[name + "_Channel"].data.vertices)[5::15]
            points = [v.co * 1000 for v in runs]
            sill = [
                p.z - 850 - 0.037 * (p.y - 338)
                for p in points
                if p.z < 890 and (-400 < p.y < 215 or 453 < p.y < 1064)
            ]
            assert len(sill) >= 10 and max(map(abs, sill)) < 0.08, (name, sill)
        for name in (rear + "_Pane", rear + "_Quarter", rear + "_Runner", rear + "_Channel"):
            assert not objects[name].data.validate(verbose=True), name
            for v in objects[name].data.vertices:
                _, y, z = v.co * 1000
                lo, hi = bounds[round(z)]
                assert lo < y < hi, (name, y, z, lo, hi)
                clearance = min(clearance, y - lo, hi - y)
        print(f"Smallest side clearance, including hidden rubber flanges: {clearance:.2f} mm")
        # Sample the straight runs of the actual rubber and guide in side elevation.
        for name, offset, stride in [
            (front + "_Channel", -46, 15),
            (rear + "_Channel", 46, 15),
            (rear + "_Runner", 555, 12),
        ]:
            rows = list(objects[name].data.vertices)[::stride]
            deviations = []
            for v in rows:
                _, y, z = v.co * 1000
                delta = y - 338 - 0.107 * (z - 850) - offset
                if 918 < z < 1164 and abs(delta) < 20:
                    deviations.append(delta)
            assert len(deviations) >= 5 and max(deviations) - min(deviations) < 0.3, (name, deviations)
        print(f"OK door {suffix}: separate skin, contained glass and parallel guide")


def check_hatch(objects):
    from mathutils.bvhtree import BVHTree

    for name in ("Tailgate_OuterSkin", "Tailgate_LowerSeal", "Tailgate_Seal"):
        bm = bmesh.new()
        try:
            bm.from_mesh(objects[name].data)
            bm.faces.ensure_lookup_table()
            assert all(f.calc_area() > 1e-10 for f in bm.faces), name
            # The black joint is soft and out of sight: it may bunch up in the corners. The sheet may not.
            slots = objects[name].material_slots
            soft = {i for i, m in enumerate(slots) if m.name.startswith("ApertureEPDM")} if name == "Tailgate_OuterSkin" else ()
            tree = BVHTree.FromBMesh(bm)
            for i, j in tree.overlap(tree):
                if i < j and bm.faces[i].material_index not in soft and bm.faces[j].material_index not in soft:
                    assert not set(bm.faces[i].verts).isdisjoint(bm.faces[j].verts), (name, i, j)
        finally:
            bm.free()
    print("OK tailgate: no self-intersection or degenerate face on panel and both seals")


def check_exterior(scene):
    objects = scene.objects
    check_hatch(objects)
    for version in ("Five_", "Three_"):
        roof = next(o for o in objects if o.name.startswith(version + "QuarterAndRoof"))
        end = max(v.co.y for v in roof.data.vertices if v.co.z > 1.28)
        assert 1.45 < end < 1.47, (roof.name, end)
    for pane in ("Windscreen", "WindscreenRear"):
        for tag in ("Pane", "EdgeRubber", "Ceramic"):
            assert not objects[pane + "_" + tag].data.validate(verbose=True)
    for name in (
        "Tailgate_OuterSkin",
        "Badge_back_Monogram",
        "WiperRear",
        "WindscreenRear_Pane",
        "WindscreenRear_Heater",
        "OpticCentre_Brake",
    ):
        assert objects[name].parent == objects["Hayon"], name
    for root in ("WiperDriver", "WiperPassenger", "WiperRear"):
        for part in ("Rubber", "Latch", "Spine", "Bridge0"):
            assert objects[root + "_" + part].parent == objects[root]
    assert objects["WingMirror_Right_Glass"].dimensions.x < objects["WingMirror_Left_Glass"].dimensions.x
    for name in (
        "Cabin_PedalBrake_Plate",
        "Cabin_PedalClutch_Plate",
        "Cabin_PedalGas_Plate",
        "Five_HandleLFrontLever",
        "Five_HandleLFrontBarrel",
        "Three_HandleLFrontLever",
        "Cabin_StalkLeft_Body",
        "Cabin_StalkRight_Body",
        "AerialLong_Helix",
    ):
        assert not objects[name].data.validate(verbose=True), name
    for tag in ("LockPin", "LockCollar"):
        assert sum(o.name.endswith(tag) for o in objects) == 6
    assert sum("Monogram" in o.name for o in objects) == 21
    check_doors(objects)


def check_cabin(scene):
    objects = scene.objects
    for prefix, count in [("Cabin_Air", 2), ("Cabin_DashOutletL", 1), ("Cabin_DashOutletR", 1)]:
        blades = [o for o in objects if o.name.startswith(prefix + "Louvre")]
        assert len(blades) == 6 * count
        assert all(o.parent and o.parent.name.startswith(prefix + "Cassette") for o in blades)
        assert sum(o.name.startswith(prefix + "Guide") for o in objects) == 5 * count
        assert sum(o.name.startswith(prefix + "Regulator") for o in objects) == 1
    assert sum(o.name.startswith("Cabin_Cluster_Needle_") for o in objects) == 4
    for label in ("Left", "Right"):
        wheel = objects["Cabin_SeatHeat_" + label + "Wheel"]
        assert wheel.hide_render and objects["Cabin_SeatHeat_" + label + "Numbers"].parent == wheel
    for tag in ("SwitchBlankL", "TractionButton", "HazardButton", "DemistButton", "SwitchBlankR"):
        cap = objects["Cabin_" + tag]
        assert not cap.hide_render and len(cap.data.vertices) > 500, tag
    assert objects["Cabin_TractionButton"].matrix_world.translation.x > 0
    assert objects["Cabin_DemistButton"].matrix_world.translation.x < 0
    assert not objects["Cabin_HazardLens"].hide_render
    for key in ["Cabin_DashClusterCowl", "Cabin_DashVisor", "Cabin_Cluster_Lens", "Cabin_DashGloveDoor"]:
        obj = objects[key]
        assert len(obj.data.vertices) > 500 and not obj.hide_render, key
    door = objects["Cabin_DashGloveDoor"]
    points = [door.matrix_world @ v.co for v in door.data.vertices]

    def at(z):
        return min(points, key=lambda p: (p.x + 0.354) ** 2 + (p.z - z) ** 2)

    top, bottom = at(0.745), at(0.542)
    setback = (top.y - bottom.y) * 1000
    print(f"Glovebox centre top/bottom delta Y {setback:.1f} mm (model only)")
    assert 65 < setback < 145
    assert not objects["Cabin_Radio_UI_Text_White"].hide_render
    assert all(
        o.hide_render
        for o in objects
        if o.type == "MESH" and o.name.startswith(("Cabin_Gamma_", "Cabin_Climatronic_", "Three"))
    )


for name in ["Controle-3p", "Atelier", "Habitacle"]:
    bpy.ops.wm.open_mainfile(filepath=os.path.abspath(f"Art/{name}.blend"), load_ui=False, use_scripts=False)
    scene = bpy.context.scene
    bpy.context.view_layer.update()
    images = [i for i in bpy.data.images if i.source == "FILE" and i.users > 0]
    assert all(i.packed_file for i in images), [i.name for i in images if not i.packed_file]
    assert scene.camera and scene.render.engine == "CYCLES"
    assert scene.objects["AerialShort_Stub"].hide_render
    for part in ("Aerial_Gasket", "Aerial_Foot", "Aerial_Socket", "AerialLong_Boot", "AerialLong_Mast", "AerialLong_Helix"):
        assert not scene.objects[part].hide_render, part
    if name == "Controle-3p":
        assert any(o.name.startswith("Three") and not o.hide_render for o in scene.objects)
        assert not any(o.name.startswith("Five") and not o.hide_render for o in scene.objects)
        assert any(m.type == "WIREFRAME" for o in scene.objects for m in o.modifiers)
    else:
        check_exterior(scene)
        check_cabin(scene)
    print(f"OK {name}: {len(scene.objects)} objects, {len(images)} packed images")
assert scene.camera.name == "Vue · Conduite"
assert sum(o.type == "CAMERA" for o in scene.objects) == 9
if "preview" in sys.argv:
    scene.render.resolution_percentage = 42
    scene.cycles.samples = 6
    scene.render.filepath = os.path.abspath(".build/scene-checks/Habitacle.jpg")
    bpy.ops.render.render(write_still=True)
print("All Blender checks passed")
