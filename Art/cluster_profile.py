"""Common contours for the dial carrier, lens, sealing land and recessed bezel.

The coordinates are proportions read from a front view of the owner's cluster.
All dimensions are estimates in mm relative to the centre of the fitted part.
"""

from sculpt import spline

# Upper contour from the highest central point through the two shoulders.
TOP = (
    (0, 79),
    (37, 77),
    (68, 73),
    (92, 67),
    (111, 57),
    (128, 43),
    (140, 28),
    (150, 8),
    (155, -11),
    (158, -34),
    (158.7, -47),
)
BOTTOM = (
    (0, -67),
    (48, -69),
    (84, -72),
    (114, -75),
    (135, -76),
    (145, -74.7),
    (151, -71),
    (155, -66),
    (158, -58),
    (158.7, -47),
)


def section(offset=0):
    # Hermite on the travel parameter keeps the tangent vertical at each end.
    nodes = TOP + tuple(reversed(BOTTOM[:-1]))
    coords = [[(i, value) for i, value in enumerate(axis)] for axis in zip(*nodes)]
    half = [tuple(spline(axis, k / 5) for axis in coords) for k in range(5 * (len(nodes) - 1) + 1)]
    path = half + [(-x, z) for x, z in reversed(half[1:-1])]
    result = []
    for i, (x, z) in enumerate(path):
        ax, az = path[i - 1]
        bx, bz = path[(i + 1) % len(path)]
        nx, nz = az - bz, bx - ax
        length = (nx * nx + nz * nz) ** 0.5
        result.append((x + offset * nx / length, z + offset * nz / length))
    return result


def outline(offset=0, scale=1):
    return [(-x * scale / 850, z * scale / 850) for x, z in section(offset)]


def surround(dash):
    def rim(inset, y):
        return [(320 + x, y - 3 * (x / 159) ** 2, 875 + z) for x, z in section(inset)]

    rings = [
        (5, -408),
        (5, -383),
        (4, -370),
        (4, -361),
        (3.8, -356),
        (3, -354),
        (2, -353.7),
        (0.6, -354.5),
        (0, -357),
        (-0.7, -361),
        (-1.4, -376),
        (-1.5, -388),
    ]
    dash.grid("ClusterCowl", [rim(i, y) for i, y in rings], dash.lower, True)
    dash.grid("Binnacle", [rim(4, -408), rim(4, -393)], dash.gap, True, True)
    # Continuous sculpted infill between the inner sealing lip and the outer hood.
    rows = []
    for t, depth in [
        (0, -374),
        (0.02, -364),
        (0.07, -357),
        (0.18, -353),
        (0.48, -349),
        (0.84, -346),
        (1, -350),
    ]:
        row = []
        for x, z in section(4):
            high = max(0, (z + 12) / 95)
            low = max(0, (-z - 26) / 54)
            px = x * (1 + 0.122 * t)
            # Terminate the arch between inner and outer hood surfaces.
            target = -48 + 168 * max(0.001, 1 - (x * 1.122 / 181) ** 2) ** 0.46
            blend = min(1.0, high * 3)
            pz = z + t * ((target - z) * blend - 12 * low)
            row.append((320 + px, depth - 11 * t * (x / 160) ** 2, 875 + pz))
        rows.append(row)
    dash.grid("BinnacleBridge", rows, dash.pad, True)
