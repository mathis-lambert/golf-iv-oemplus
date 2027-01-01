"""Upper aperture and instrument surround, in millimetres. Fillets are stepped
across the lip of the housing, not applied to the entire visible surface."""

from math import cos, sin, pi
from cluster_profile import surround


def arch(dash):
    # Asymmetric hood section from the base of the pod to its centre.
    # The outer crown returns into the pad at each foot. Shape the opening
    # around the two main dials, leaving the raised auxiliary gauges in the middle.
    profile = [
        (-753, 117, 43),
        (-669, 160, 63),
        (-584, 183, 101),
        (-525, 191, 134),
        (-462, 193, 153),
        (-403, 192, 167),
        (-367, 190, 173),
        (-343, 188, 176),
        (-329, 186.5, 176),
        (-323, 185, 175),
        (-320, 183, 173.5),
        (-319, 180.7, 171),
        (-319, 179.6, 169.5),
        (-320, 178.3, 168),
        (-323, 177, 167),
        (-327, 176, 166),
        (-335, 175, 165),
        (-350, 173, 164),
        (-373, 169, 160),
        (-406, 165, 155),
    ]
    rows = []
    for y, w, h in profile:
        row = []
        for i in range(-64, 65):
            angle = pi * 0.5 * i / 64
            f = sin(angle)
            crown = cos(angle) ** 0.92
            z = 827 + h * crown
            row.append((320 + w * f, y - 24 * f * f, z))
        row.insert(0, (320 - w + 0.6, row[0][1] - 1, 788))
        row.append((320 + w - 0.6, row[-1][1] - 1, 788))
        rows.append(row)
    dash.grid("Visor", rows[:14], dash.pad, reverse=True)
    dash.grid("VisorInterior", rows[13:], dash.lower, reverse=True)
    for k in (0, -1):
        dash.mesh("VisorReturn", [r[k] for r in rows], [tuple(range(len(rows)))], dash.lower)
    surround(dash)
    rows = []
    for k in range(-62, 63):
        t = k / 62
        x = 320 + 174 * t
        z = 804 - 13 * t * t
        y = -330 - 18 * t * t
        # The lower pad tilts back underneath the steering column.
        rows.append(
            [
                (x, y + v, z + u)
                for v, u in [
                    (-84, -27),
                    (-23, -34),
                    (-7, -27),
                    (-2, -18),
                    (0, -7),
                    (-1, -2),
                    (-4, 0),
                    (-14, 1),
                    (-65, -3),
                ]
            ]
        )
    dash.grid("ColumnLip", rows, dash.lower, True, True)
