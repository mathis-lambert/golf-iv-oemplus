"""Illustrative Golf 1J disc packages. PR codes and unsurveyed parts in refs-roues.md."""

from math import cos, sin, tau
from wheels import HUB_OFFSET
from wheel_mesh import Mesh, pierced_plate, polar, tube


def spacer(steel):
    # X=0 lies on the contact face. Only X scales when previewing another thickness.
    return pierced_plate("Plate", steel, 28.55, 67, 0, 10, 8)


def disc(front, iron, steel, rotor):
    radius, height, thickness = (140, 37, 22) if front else (115, 40, 9)
    rear = HUB_OFFSET - height
    face = rear + thickness
    hat = pierced_plate("Hat", steel, 32.5, 72, HUB_OFFSET - 7, HUB_OFFSET)
    carrier = Mesh()
    carrier.turn(
        [
            (67, HUB_OFFSET - 7),
            (72, HUB_OFFSET - 0.1),
            (75, HUB_OFFSET - 3),
            (75, face),
            (81, face),
            (82, face - 2),
            (82, face - 6),
            (68, face - 6),
        ],
        64,
    )
    carrier.turn([(28.4, 47), (28.4, HUB_OFFSET), (32.4, HUB_OFFSET), (32.4, 22), (24, 17), (24, 47)], 36)
    disc = Mesh()
    tracks = [(rear, rear + 6.6), (face - 6.6, face)] if front else [(rear, face)]
    for x0, x1 in tracks:
        disc.turn(
            [
                (80, x0),
                (radius - 1, x0),
                (radius, x0 + 1),
                (radius, x1 - 1),
                (radius - 1, x1),
                (radius - 2, x1),
                (radius - 3, x1 - 0.17),
                (84, x1 - 0.17),
                (83, x1),
                (80, x1),
            ],
            80,
        )
    if front:
        # Ventilation slots between the two friction plates, radially open.
        for i in range(36):
            a = i * tau / 36
            loops = [
                carrier.ring(
                    polar(r, a + sign * 2 / r, x) for r, sign in ((81, -1), (138, -1), (138, 1), (81, 1))
                )
                for x in (rear + 6.6, face - 6.6)
            ]
            carrier.loft(loops, caps=True)
    return [hat, carrier.object("HatCarrier", iron), disc.object("Disc", rotor)]


def arc(r, s, x, radius):
    angle = s / radius
    return x, r * cos(angle), r * sin(angle)


def pads(front, material):
    radius, width, x0, x1 = (140, 68, 1, 23) if front else (115, 43, -2, 7)
    inner = radius - (49 if front else 35)
    outer = radius - 3
    mesh = Mesh()
    height = 19 if front else 16
    for start, sign in ((x0, -1), (x1, 1)):
        profiles = []
        for offset, inset in ((0.25, 4), (height - 5, 4), (height - 4, 0), (height, 0)):
            x = start + sign * offset
            w = width - inset
            loops = []
            for j in range(9):
                s = w * (j / 4 - 1)
                taper = 7 * abs(s / w) ** 4
                loops.append(arc(inner + inset + taper, s, x, radius))
            for j in range(9):
                s = w * (1 - j / 4)
                taper = 4 * abs(s / w) ** 4
                loops.append(arc(outer - inset - taper, s, x, radius))
            profiles.append(mesh.ring(loops))
        mesh.loft(profiles, caps=True)
    return mesh.object("PadPair", material)


def bridge(front, mat):
    """Two shaped claws and a bored saddle over the pads, with a central inspection port."""
    mesh = Mesh()
    radius = 140 if front else 115
    # Draw the U-section of the casting. At the middle of the caliper the legs stop
    # above the inboard piston boot and form an arch over the friction material.
    # Each vector runs from the pad-facing surface to the crown of the cast bridge.
    # Sections are oriented around the bend and the claw toes, not Cartesian boxes.
    if front:
        stations = [
            ((43, 91), (50, 91), 25, 41),
            ((42, 94), (53, 94), 21, 46),
            ((42, 108), (57, 108), 21, 52),
            ((42, 121), (58, 121), 18, 55),
            ((42, 131), (58, 131), 12, 57),
            ((42, 138), (57, 146), 0, 59),
            ((40, 142), (54, 154), 0, 59),
            ((34, 143), (43, 159), 0, 59),
            ((18, 143), (18, 161), 0, 58),
            ((12, 143), (12, 161), 6, 58),
            ((-5, 143), (-5, 160), 12, 57),
            ((-20, 143), (-21, 157), 16, 55),
            ((-25, 138), (-34, 152), 16, 52),
            ((-26, 125), (-42, 128), 13, 50),
            ((-26, 107), (-41, 107), 12, 47),
            ((-26, 97), (-38, 97), 12, 39),
        ]
    else:
        stations = [
            ((24, 76), (31, 76), 14, 30),
            ((23, 80), (35, 80), 12, 36),
            ((23, 97), (37, 97), 11, 39),
            ((23, 106), (37, 106), 5, 40),
            ((23, 112), (36, 116), 0, 41),
            ((20, 117), (33, 126), 0, 41),
            ((15, 118), (23, 131), 0, 40),
            ((10, 118), (10, 132), 8, 40),
            ((-10, 118), (-10, 132), 10, 39),
            ((-20, 118), (-26, 131), 10, 39),
            ((-23, 115), (-35, 124), 10, 37),
            ((-24, 100), (-39, 100), 10, 35),
            ((-24, 82), (-36, 82), 10, 32),
        ]
    for sign in (-1, 1):
        loops = []
        for (x0, r0), (x1, r1), lo, hi in stations:
            edge = [
                (0, lo + 2),
                (0, hi - 3),
                (0.14, hi - 0.6),
                (0.36, hi),
                (0.76, hi),
                (0.94, hi - 1),
                (1, hi - 4),
                (1, lo if lo == 0 else lo + 2),
                (0.85, lo),
                (0.15, lo),
            ]
            if lo == 0:
                edge[0] = (0, 0)
            loops.append(
                mesh.ring(
                    (arc(r0 + t * (r1 - r0), sign * s, x0 + t * (x1 - x0), radius) for t, s in edge),
                    weld=True,
                )
            )
        mesh.faces.extend([loops[0], loops[-1]])
        for i in range(1, len(loops)):
            a, b = loops[i - 1 : i + 1]
            for j in range(len(a)):
                if stations[i - 1][2] == 0 and stations[i][2] == 0 and j in (8, 9, 0):
                    continue
                mesh.faces.append((a[j - 1], a[j], b[j], b[j - 1]))
    return mesh.object("Caliper", mat, 58)


def hardware(front, steel, iron, black):
    radius = 114 if front else 90
    piston = 27 if front else 19
    barrel = Mesh()
    barrel.turn(
        [(piston + 5, -22), (piston + 8, -28), (piston + 8, -52), (piston + 5, -57), (piston - 3, -59)],
        24,
        (radius, 0),
        caps=True,
    )
    boot = Mesh()
    boot.turn(
        [(piston, -26), (piston + 1, -22), (piston + 2, -21), (piston + 1, -19), (piston, -18)],
        24,
        (radius, 0),
        caps=True,
    )
    guides = Mesh()
    for side in (-1, 1):
        y = radius - 15
        z = (58 if front else 40) * side
        guides.turn(
            [
                (7, -68),
                (10, -64),
                (10, -62),
                (9, -56),
                (11, -54),
                (10, -52),
                (11, -49),
                (9, -40),
                (10, -35),
                (10, -20),
            ],
            12,
            (y, z),
            caps=True,
        )
        tube(guides, [(-41, radius - 3, side * 27, 11), (-36, y, z, 13)], 10)
    y = radius + 15
    guides.turn([(5, -62), (5, -68), (4, -70), (3, -77)], 6, (y, 13), caps=True)
    return [
        barrel.object("Piston", iron),
        boot.object("PistonBoot", black),
        guides.object("CaliperHardware", steel),
    ]


def build(axle, steel, iron, rotor, black):
    front = axle == 0
    return (
        disc(front, iron, steel, rotor)
        + [pads(front, black), bridge(front, iron)]
        + hardware(front, steel, iron, black)
    )
