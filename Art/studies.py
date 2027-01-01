"""Mechanical inspection views. Transforms apply to the real, editable assemblies."""
from contextlib import contextmanager
from math import radians
from mathutils import Matrix

import articulation


@contextmanager
def study(parts, originals, transform):
    # Keep meshes and camera presets independent of each inspection.
    state = [(obj, obj.hide_render, obj.matrix_world.copy()) for obj in parts]
    base = originals[:]
    try:
        for index, (obj, mat) in enumerate(base):
            move = transform(obj)
            if move is None:
                obj.hide_render = True
            else:
                originals[index] = (obj, move @ mat)
        yield
    finally:
        originals[:] = base
        for obj, hidden, mat in state:
            obj.matrix_world = mat
            obj.hide_render = hidden


def doors(obj):
    hinge = articulation.door_axis(obj)
    if not hinge or not hinge[0].endswith("gauche"):
        return Matrix.Identity(4)
    name, axis = hinge
    angle = -48 if "avant" in name else -43
    pivot = Matrix.Translation(axis)
    return pivot @ Matrix.Rotation(radians(angle), 4, "Z") @ pivot.inverted()


def front(obj):
    """Housing, bulbs, bowls, trim, seal and glass. The gaps are illustrative."""
    name = obj.name
    if not name.startswith("OpticFrontL_") or "Repeater" in name or "_Side" in name:
        return None
    part = name.split("_", 1)[1]
    if part == "RearCase":
        offset = 0.39
    elif part in ("Sockets", "CapsulesCover") or part.endswith(("_Bulb", "AmberCover")):
        offset = 0.19
    elif part == "Cover":
        offset = -0.48
    elif part in ("Gasket", "Ribbing", "LowerShelf", "HousingChrome"):
        offset = -0.268
    elif part.endswith("PrismCover") or part in ("CondenserCover", "H7Cap"):
        offset = -0.123
    else:
        offset = 0
    return Matrix.Translation((-0.55, offset + 1.905, -0.422))


def wheel(obj):
    tag = obj.name
    if not tag.startswith(("Star_FL_", "Brake_FL_", "Suspension_FL_")):
        return None
    if tag.startswith("Suspension"):
        shift = -0.53
    elif tag.startswith("Brake"):
        shift = -0.15
    elif "_Tyre" in tag:
        shift = 0.34
    elif tag.endswith(("_Bolt", "_Shank", "_Cap", "_Logo", "_Roundel", "_Emblem")) or "_Roundel" in tag:
        shift = 1.15
    else:
        shift = 0.79
    return Matrix.Translation((shift - 1.01, 1.2135, 0.055))
