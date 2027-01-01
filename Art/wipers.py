"""Mk IV articulated steel blades, side pins, yokes and washer spindle.

The generated mesh uses final chassis dimensions. Every movable assembly uses
local Z for its spindle and is shared by the DCC scene and the macOS viewer.
"""

from math import sin, cos, tau
from mathutils import Vector, Matrix
from coachwork import surface, oval
from glazing import Screen


def world(point):
    x, y, z = point
    return Vector((1.029 * x, y, 48 + z * 1.03))


def assembly(name, pivot_x, start, reach, blade, pitch, materials):
    steel, rubber, cap, zinc = materials
    rear = name == "WiperRear"
    pane = Screen(rear)
    origin = world(pane.point(pivot_x / 1.029, start))
    rotation = Matrix.Rotation(pitch, 3, "X")
    frame = Matrix.Translation(origin * 0.001) @ rotation.to_4x4()
    pieces = []

    def add(suffix, rows, mat):
        obj = surface(name + suffix, rows, mat, wrap=True, cap=True)
        if pieces:
            obj.parent = pieces[0]
        else:
            obj.matrix_world = frame
        pieces.append(obj)
        return obj

    def spindle(label, profile, mat, n=40):
        add(
            label,
            [[(r * cos(i * tau / n), r * sin(i * tau / n), z) for i in range(n)] for z, r in profile],
            mat,
        )

    spindle("", [(-11, 11), (0, 14), (1, 19), (4, 19), (6, 16.5), (7, 11), (13, 11), (14, 10)], rubber)
    spindle("_Pivot", [(5, 11), (16, 11), (17, 9), (23, 8), (24, 7)], zinc, 12)
    spindle("_Hood", [(11, 15), (13, 15.8), (21, 15.7), (24, 14.9), (26, 12), (27, 9), (27, 2)], cap)
    if rear:
        spindle("_Washer", [(26, 4.2), (27.5, 4.1), (28, 3.8), (28.2, 2.1), (27, 1.9)], rubber, 24)

    # Flex to the actual compound curvature of the glass at the rest position.
    def contact(distance):
        x = (pivot_x - distance) / 1.029
        if rear:
            t = 41 + distance * 0.013
        elif name == "WiperDriver":
            t = 25 + min(distance / 250, 1) * 37 + 0.012 * distance
        else:
            t = 20 + 0.037 * distance
        return rotation.transposed() @ (world(pane.point(x, t)) - origin)

    def sample(d):
        if d < reach:
            t = d / reach
            tip = contact(reach)
            return Vector((-d, tip.y * (0.16 * t + 0.84 * t * t * (3 - 2 * t)), tip.z * t * t))
        return contact(d)

    def rod(label, stations, mat, section=oval(16, 0.42), base=contact):
        rows = []
        for d, w, h, rise in stations:
            row = []
            for u, v in section:
                row.append(base(d) + Vector((0, w * u, h * v + rise)))
            rows.append(row)
        add(label, rows, mat)

    # Moulded cover over the nut, pressed channel and spring-steel tapered arm.
    rod(
        "_Root",
        [
            (0, 13, 5, 16),
            (7, 14, 7, 17),
            (14, 13, 6.6, 17.4),
            (33, 11, 6.5, 19),
            (42, 10, 6, 20),
            (46, 9.7, 5.6, 20),
            (49, 8.5, 5, 20),
        ],
        cap,
        base=sample,
    )
    rod(
        "_Arm",
        [
            (43, 8, 4, 19),
            (49, 9.2, 5.6, 20),
            (53, 9.5, 6.3, 20),
            (92, 8, 6.1, 22),
            (108, 7.5, 6, 22),
            (118, 7.1, 5, 23),
            (130, 5.1, 3.4, 24),
        ]
        + [
            (130 + (reach - 130) * i / 16, 5.1 - i * 0.073, 3.4 - i * 0.092, 24 + 2 * sin(tau * i / 32))
            for i in range(1, 17)
        ],
        steel,
        base=sample,
    )
    rod(
        "_Latch",
        [
            (reach + d, w, h, 20)
            for d, w, h in [
                (-23, 6, 5),
                (-19, 7, 7),
                (-10, 7, 7),
                (9, 7, 7),
                (15, 6.7, 6),
                (17, 5.9, 5),
                (18, 4, 3),
            ]
        ],
        cap,
    )
    # A thin wiping edge, hinged neck, backing and crimped spring rails.
    profile = [
        (-0.3, 0.1),
        (0.3, 0.1),
        (1.2, 2.3),
        (0.45, 3.1),
        (0.45, 4.6),
        (3.3, 5),
        (3.3, 6.5),
        (2, 6.6),
        (2, 7.3),
        (3.2, 7.5),
        (3.2, 9),
        (-3.2, 9),
        (-3.2, 7.5),
        (-2, 7.3),
        (-2, 6.6),
        (-3.3, 6.5),
        (-3.3, 5),
        (-0.45, 4.6),
        (-0.45, 3.1),
        (-1.2, 2.3),
    ]
    run = [reach + blade * (i / 40 - 0.5) for i in range(41)]
    rod("_Rubber", [(d, 1, 1, 0) for d in run], rubber, profile)
    rod("_Spine", [(d, 4, 0.42, 7.1) for d in run], steel)
    for k, sign in enumerate((-1, 1)):

        def link(label, values):
            rod(label + str(k), [(reach + sign * blade * p, w, h, rise) for p, w, h, rise in values], steel)

        link(
            "_Bridge",
            [
                (0, 5.8, 3, 18),
                (0.04, 5.7, 3, 18.3),
                (0.12, 5, 2.6, 17),
                (0.18, 4.5, 2.1, 15),
                (0.264, 4, 2.4, 12.5),
            ],
        )
        link(
            "_Yoke",
            [
                (0.092, 4.1, 2.5, 9),
                (0.096, 4.1, 3, 9),
                (0.16, 3.6, 1.9, 11.3),
                (0.255, 4.2, 2, 12.2),
                (0.33, 3.8, 1.8, 11.5),
                (0.416, 3.6, 1.6, 10),
                (0.457, 4, 2.7, 8.5),
            ],
        )
        for label, p in (("Clip", 0.095), ("End", 0.455)):
            d = reach + sign * blade * p
            rod("_" + label + str(k), [(d + i, 4.5, 3.2, 8.5) for i in [-4, 0, 4]], cap)
    return pieces


def build(material):
    mats = (
        material("BladeSteel", (0.013, 0.014, 0.015), 0.38, 0.32),
        material("WipingEdge", (0.003, 0.0034, 0.0036), 0, 0.62),
        material("BladePolymer", (0.009, 0.01, 0.012), 0.02, 0.38),
        material("WasherZinc", (0.088, 0.089, 0.084), 0.76, 0.36),
    )
    parts = []
    for args in [
        ("WiperDriver", 493, 6, 338, 530, 0.575),
        ("WiperPassenger", 34, 3, 362, 475, 0.592),
        ("WiperRear", 0, 37, 240, 350, -0.871),
    ]:
        parts.extend(assembly(*args, mats))
    return parts
