"""Combine independent cockpit subassemblies, omitting their construction proxies."""

import bpy
import cabin
import climate
import instruments
import sony
import shifter
import steering_variants
import dashboard
import doorcards
import footwell
import garnish
import gamma
import seats
import tunnel
import mirror
from mathutils import Matrix


def build(material, box):
    items = cabin.build(material, box)
    bpy.context.view_layer.update()
    for module in [
        dashboard,
        doorcards,
        climate,
        instruments,
        sony,
        shifter,
        steering_variants,
        footwell,
        garnish,
        gamma,
        seats,
        tunnel,
        mirror,
    ]:
        group = module.build(material, box)
        print("Asset:", module.__name__, len(group), flush=True)
        items.extend(group)
    bpy.context.view_layer.update()
    for obj in items:
        if obj.name.startswith(("Cabin_Wheel", "Cabin_Column", "Cabin_Stalk")) and not obj.name.startswith(
            ("Cabin_ColumnLower", "Cabin_ColumnCowl")
        ):
            obj.location.x -= 0.023
            obj.location.z += 0.049
        if obj.name.startswith("Cabin_Cluster_"):
            obj.matrix_world = (
                Matrix.Translation((0.320, -0.384, 0.875))
                @ Matrix.Scale(0.85, 4)
                @ Matrix.Translation((-0.343, 0.4, -0.885))
                @ obj.matrix_world
            )
        if obj.name.startswith(("Cabin_CupLid", "Cabin_Shifter_Knob_Leather")):
            obj.data.materials[0] = bpy.data.materials["Cabin_DoorWood"]
    return items
