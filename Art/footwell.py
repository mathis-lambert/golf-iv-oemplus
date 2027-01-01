"""LHD footwell. Dimensions estimated from reference, in metres."""

from math import cos, sin, tau
from cabin import _Cabin, _rounded
from finishes import grain
import pedals


def build(material, box):
    c = _Cabin(material, box)
    metal = material("Cabin_FootBrushed", (0.42, 0.424, 0.43), 0.79, 0.29)
    grain(
        metal,
        2750,
        0.13,
        0.000045,
        next(n for n in metal.node_tree.nodes if n.type == "BSDF_PRINCIPLED").inputs["Normal"],
    )
    rim = material("Cabin_Binding", (0.036, 0.035, 0.038), 0, 0.78)
    rubber = material("Cabin_PedalRubber", (0.008, 0.009, 0.009), 0, 0.64)
    for side in (-1, 1):
        for j in (0, 1):
            # The carpet rises at the bulkhead, where the mat tucks under the pedals.
            outline = []
            for i in range(96):
                a = tau * i / 96
                y = -0.221 + 0.33 * _rounded(sin(a), 0.25)
                z = 0.282 + max(-y - 0.417, 0) * 0.32
                x = side * (0.357 + (0.232 - 0.055 * max(0, (-y - 0.346) / 0.2)) * _rounded(cos(a), 0.28))
                outline.append((x, y, z + 0.006 * j))
            if j:
                c.tube("MatBinding", outline + [outline[0]], 0.0033, rim)
            else:
                # Chord strips across the width, with a returned edge.
                rows = []
                for i in range(37):
                    t = i / 36
                    y = -0.547 + t * 0.65
                    z = 0.285 + max(-y - 0.417, 0) * 0.32
                    w = (0.232 - 0.055 * max(0, (-y - 0.346) / 0.2)) * (
                        1 - abs((y + 0.221) / 0.33) ** 8
                    ) ** 0.14
                    x = side * 0.357
                    rows.append([(x - w, y, z - 0.004), (x + w, y, z - 0.004), (x + w, y, z), (x - w, y, z)])
                c.surface("FloorMat", rows, c.carpet, (x, 0, 0.28))
        for x in [0.235, 0.47]:
            c.tube("MatAnchor", [(side * x, 0.028, 0.284), (side * x, 0.028, 0.29)], 0.011, rubber)
        c.bar("KickPanel", (side * 0.627, -0.495, 0.408), (0.087, 0.26, 0.33), c.carpet, 0.041)
    return c.parts + pedals.build(material, metal, rubber)
