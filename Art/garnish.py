"""Separate trim rails, roof reveals and steering column fittings."""

import bpy
import sculpt
from math import sin, cos, tau
from cabin import _Cabin


def build(material, box):
    c = _Cabin(material, box)
    wood = bpy.data.materials["Cabin_DoorWood"]
    c.wood = wood
    sculpt.console_sides(c)
    for side in [-1, 1]:
        # Roof trim follows the outer radius of the glass, separating its two seals.
        profile = [
            (0.661, -0.684, 0.90, 0.036, 0.061),
            (0.641, -0.646, 0.972, 0.034, 0.058),
            (0.607, -0.543, 1.055, 0.033, 0.054),
            (0.566, -0.406, 1.153, 0.032, 0.053),
            (0.526, -0.261, 1.25, 0.034, 0.056),
            (0.515, -0.181, 1.291, 0.038, 0.067),
            (0.519, -0.076, 1.314, 0.043, 0.080),
            (0.532, 0.048, 1.328, 0.043, 0.115),
        ]
        c.upholstery("APillar", [(side * x, y, z, w, d) for x, y, z, w, d in profile], c.headlining)
        c.tube(
            "PillarSeal", [(side * (x - 0.008), y - d, z) for x, y, z, w, d in profile[:6]], 0.008, c.black
        )
        c.tube("WeatherStrip", [(side * (x + 0.021), y + d, z) for x, y, z, w, d in profile], 0.014, c.black)
    c.bar("RoofEdge", (0, -0.193, 1.32), (1.05, 0.131, 0.052), c.headlining, 0.027)
    c.bar("ColumnLower", (0.32, -0.343, 0.723), (0.158, 0.176, 0.087), c.black, 0.034, 0.31)
    c.bar("ColumnCowl", (0.32, -0.34, 0.759), (0.169, 0.173, 0.077), c.dash, 0.032, 0.24)
    c.tube("KeyBarrel", [(0.26, -0.304, 0.724), (0.224, -0.287, 0.721)], 0.023, c.black)
    c.tube("KeyCollar", [(0.225, -0.287, 0.721), (0.222, -0.286, 0.721)], 0.015, c.alloy)
    c.tube("KeyStem", [(0.226, -0.286, 0.721), (0.203, -0.276, 0.719)], 0.006, c.alloy)
    key = c.bar("KeyBow", (0.192, -0.269, 0.717), (0.045, 0.018, 0.032), c.black, 0.008)
    key.rotation_euler.z = -0.42
    c.tube(
        "KeyRing",
        [(0.175 + 0.012 * cos(i * tau / 32), -0.259, 0.706 + 0.017 * sin(i * tau / 32)) for i in range(33)],
        0.001,
        c.alloy,
    )
    c.bar("KeyTag", (0.172, -0.259, 0.674), (0.021, 0.004, 0.046), c.trim, 0.002)
    return c.parts
