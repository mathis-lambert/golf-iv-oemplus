"""Mk IV centre tunnel. All profile stations in mm, +Y rearwards, +X left."""

from math import cos, sin, tau, sqrt
import bpy
from cabin import _Cabin, _rounded
from shifter import spline
from finishes import grain


def sample(path, steps=4):
    n = (len(path) - 1) * steps
    return [spline(path, i / n) for i in range(n + 1)]


def metres(p):
    return tuple(0.001 * v for v in p)


def build(material, box):
    c = _Cabin(material, box)
    plastic = material("Cabin_TunnelPVC", (0.019, 0.020, 0.023), 0.012, 0.47)
    bsdf = next(n for n in plastic.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    grain(plastic, 930, 0.37, 0.00027, bsdf.inputs["Normal"])
    wood = bpy.data.materials.get("Cabin_DoorWood") or material("Cabin_DoorWood", (0.11, 0.024, 0.01), 0, 0.23)
    thread = material("Cabin_TunnelStitch", (0.061, 0.059, 0.054), 0, 0.66)
    arm_pivot = (0, 418, 527)
    brake_pivot = (32, 242, 439)

    def skin(tag, rows, mat, pivot=(0, -146, 469), loop=False):
        rows = [[metres(v) for v in row] for row in rows]
        return c.surface(tag, rows, mat, metres(pivot), loop)

    def seam(tag, path, r, mat, pivot):
        c.tube(tag, [metres(p) for p in path], r * 0.001, mat, metres(pivot))

    # Inner wall, crest, shoulder and returning outer skirt. The ashtray area
    # rises into the forward stack while the shifter rim stays level.
    front = [
        (-568, 116, 98, 429, 397, 324),
        (-527, 119, 99, 446, 411, 313),
        (-456, 120, 99, 489, 443, 282),
        (-410, 119, 90, 515, 468, 279),
        (-388, 117, 84, 516, 474, 279),
        (-360, 114, 81, 510, 473, 279),
        (-319, 110, 79, 504, 469, 279),
        (-273, 105, 77, 497, 469, 279),
        (-241, 101, 76, 493, 469, 279),
        (-195, 97, 75, 488, 469, 279),
        (-147, 94, 74, 483, 469, 279),
        (-98, 91, 73, 479, 469, 279),
        (-65, 89, 71, 474, 469, 279),
        (-49, 88, 68, 470, 467, 279),
        (-41, 87, 63, 465, 464, 279),
        (-35, 86, 59, 460, 459, 279),
    ]
    rear = [
        (-34, 85, 58, 458, 457, 279),
        (-22, 84, 60, 442, 440, 279),
        (6, 82, 60, 425, 418, 279),
        (43, 81, 60, 420, 411, 279),
        (72, 80, 60, 420, 414, 279),
        (105, 81, 60, 432, 430, 279),
        (138, 83, 60, 452, 453, 279),
        (170, 84, 60, 461, 462, 279),
        (219, 84, 60, 462, 463, 279),
        (286, 84, 60, 460, 461, 279),
        (372, 83, 60, 457, 458, 279),
        (439, 81, 60, 451, 452, 279),
        (480, 79, 60, 443, 444, 283),
        (502, 75, 57, 432, 433, 295),
        (508, 73, 56, 426, 427, 305),
        (512, 69, 55, 416, 417, 315),
    ]
    for sign in (-1, 1):
        for label, stations in [("Front", front), ("Rear", rear)]:
            rows, parting = [], []
            for y, w, i, h, deck, b in sample(stations):
                m = (w + i) * 0.5
                outer = w + min(13, max(0, -y / 20))
                rise = max(1, h - deck)
                contour = [
                    (i - 3, deck - 10),
                    (i - 2, deck - 1.6),
                    (i, deck - 0.3),
                    (i + 1, deck + rise * 0.36),
                    (i + 2.6, deck + rise * 0.82),
                    (m - 1, h + 0.25),
                    (m + 2, h),
                    (w - 2, h - 2),
                    (w + 0.25, h - 7),
                    (w + 1.6, h - 17),
                    (w + 2, h - 32),
                    (outer, (h + b) * 0.5),
                    (outer + 1, b + 22),
                    (outer, b + 4),
                    (outer - 2, b + 1),
                    (outer - 6, b + 1),
                    (outer - 7, b + 8),
                    (w - 5, (h + b) * 0.5),
                    (w - 7, h - 25),
                    (i - 4, deck - 18),
                ]
                rows.append([(sign * x, y, z) for x, z in contour])
                parting.append((sign * (w + 2.12), y, h - 30))
            skin("CentreTunnel" + label + "Cheek", rows, plastic)
            seam("CentreTunnelParting", parting, 0.63, c.black, (0, 0, 410))

    # Annulus at the exact footprint of shifter.rrect. The centre is open.
    def ring(r, z):
        row = []
        for i in range(96):
            a = tau * (i + 0.5) / 96
            x, y = cos(a), sin(a)
            scale = min(75 / abs(x), 92 / abs(y))
            # Intersection with the 132 x 166 mm radiused mounting cutout.
            radius = min(66 / abs(x), 83 / abs(y))
            if abs(radius * x) > 30 and abs(radius * y) > 47:
                d = abs(x) * 30 + abs(y) * 47
                radius = d + sqrt(max(0, d * d + 36**2 - 30**2 - 47**2))
            q = radius + (scale - radius) * r
            row.append((x * q, y * q - 146, z))
        return row

    skin(
        "CentreTunnelBootSeat",
        [
            ring(t, z)
            for t, z in [
                (-0.22, 463),
                (-0.24, 468),
                (-0.08, 469),
                (0.05, 469.2),
                (0.18, 469.7),
                (0.46, 469.8),
                (0.94, 469),
                (1.04, 468),
                (1.04, 461),
                (0.5, 461),
            ]
        ],
        plastic,
        loop=True,
    )
    # Front lip under the shifter boot and the transition between the two mouldings.
    skin(
        "CentreTunnelSkirt",
        [
            [
                (x, y + dy, z + dz)
                for dy, dz in [
                    (-8, -9),
                    (-8, -4),
                    (-4, -2),
                    (-2, 0.1),
                    (-1, 0.5),
                    (0.1, 0.2),
                    (1, -1.7),
                    (1, -6),
                    (0, -9),
                ]
            ]
            for x, y, z in sample(
                [
                    (-74, -54, 468.4),
                    (-66, -53, 469),
                    (-45, -51, 469.5),
                    (0, -50, 469.6),
                    (45, -51, 469.5),
                    (66, -53, 469),
                    (74, -54, 468.4),
                ]
            )
        ],
        plastic,
    )
    skin(
        "CentreTunnelBridge",
        [
            [
                (x, y, z + d)
                for x, d in [(-76, -10), (-76, -2), (-72, 0), (0, 0.3), (72, 0), (76, -2), (76, -10)]
            ]
            for y, z in sample([(-416, 465), (-367, 463), (-281, 462), (-256, 465), (-244, 469), (-236, 469)])
        ],
        c.black,
    )

    # Hinged, clear-coated lid with convex centre, downturned nose and flush pull.
    ash = (0, -382, 481)
    path = [
        (-385, 72, 495),
        (-383, 76, 496),
        (-373, 78, 496),
        (-349, 77, 493),
        (-314, 75, 485),
        (-281, 73, 476),
        (-264, 71, 472),
        (-259, 69, 470),
        (-257, 65, 466),
    ]
    rows = []
    for y, w, h in sample(path):
        rows.append(
            [
                (w * x, y + 3 * (1 - x * x), h + z)
                for x, z in [
                    (-0.98, -8),
                    (-1, -3),
                    (-1, -1),
                    (-0.989, 0.5),
                    (-0.96, 1.3),
                    (-0.89, 1.9),
                    (-0.63, 2.7),
                    (-0.28, 3.3),
                    (0, 3.46),
                    (0.28, 3.3),
                    (0.63, 2.7),
                    (0.89, 1.9),
                    (0.96, 1.3),
                    (0.989, 0.5),
                    (1, -1),
                    (1, -3),
                    (0.98, -8),
                    (0.6, -9),
                    (-0.6, -9),
                ]
            ]
        )
    skin("CentreTunnelLacquer", rows, wood, ash)
    for label, mat, dy, dz in [("Slot", c.black, 0, 0), ("Pull", c.alloy, 1.8, 1.4)]:
        rows = []
        for x, s in sample(
            [
                (-61, 0.12),
                (-60, 0.69),
                (-57, 0.97),
                (-48, 1),
                (0, 1),
                (48, 1),
                (57, 0.97),
                (60, 0.69),
                (61, 0.12),
            ]
        ):
            bow = 1 - (x / 70) ** 2
            rows.append(
                [
                    (
                        x,
                        -266 + 2 * bow + dy + 3 * s * cos(a * tau / 16),
                        474 + 2.3 * bow + dz + 1.36 * s * sin(a * tau / 16),
                    )
                    for a in range(16)
                ]
            )
        skin("CentreTunnelAsh" + label, rows, mat, ash)

    # Saddle drops behind the boot and rises to a pair of offset wells.
    skin(
        "CentreTunnelSaddle",
        [
            [
                (x, y, z + d)
                for x, d in [
                    (-71, -15),
                    (-71, -5),
                    (-64, -1),
                    (-56, 0),
                    (-42, -1),
                    (0, -2),
                    (42, -1),
                    (56, 0),
                    (64, -1),
                    (71, -5),
                    (71, -15),
                ]
            ]
            for y, z in sample(
                [
                    (-55, 468),
                    (-45, 465),
                    (-35, 460),
                    (-26, 444),
                    (-9, 425),
                    (18, 414),
                    (42, 411),
                    (70, 414),
                    (94, 424),
                    (105, 429),
                ]
            )
        ],
        plastic,
    )

    def rear_z(y):
        return (
            463
            - 0.030 * max(0, y - 201)
            - 34 * min(1, max(0, (169 - y) / 65)) ** 1.8
            - 21 * max(0, (y - 421) / 86) ** 2
        )

    def well(label, cx, cy, dx, dy, w, length, drop):
        rows = []
        for a, b, r, d in [
            (dx, dy, 0.11, -9),
            (dx, dy, 0.11, -1),
            (dx, dy, 0.11, 0),
            (w + 3, length + 3, 0.27, 0.25),
            (w + 1, length + 1, 0.29, 0),
            (w, length, 0.31, -1.7),
            (w - 0.4, length - 0.4, 0.31, -5),
            (w - 2, length - 2, 0.33, -drop + 7),
            (w - 4, length - 4, 0.36, -drop + 2),
            (w - 9, length - 9, 0.39, -drop),
        ]:
            rows.append(
                [
                    (cx + a * _rounded(cos(tau * i / 64), r), y, rear_z(y) + d)
                    for i in range(64)
                    for y in [cy + b * _rounded(sin(tau * i / 64), r)]
                ]
            )
        # Return the underside around the recess, leaving the full interior depth open.
        rows.extend(
            [
                [
                    (cx + a * _rounded(cos(tau * i / 64), r), y, rear_z(y) + d)
                    for i in range(64)
                    for y in [cy + b * _rounded(sin(tau * i / 64), r)]
                ]
                for a, b, r, d in [
                    (3, 6, 0.86, -drop),
                    (2, 5, 0.86, -drop - 3),
                    (w - 6, length - 6, 0.37, -drop - 3),
                    (w + 1, length + 1, 0.32, -drop + 3),
                    (w + 3, length + 3, 0.27, -8),
                ]
            ]
        )
        skin("CentreTunnel" + label, rows, plastic, loop=True)
        bottom = [
            [
                (
                    cx + w2 * _rounded(cos(tau * i / 32), 0.62),
                    cy + l2 * _rounded(sin(tau * i / 32), 0.62),
                    rear_z(cy + l2 * _rounded(sin(tau * i / 32), 0.62)) + dz - drop,
                )
                for i in range(32)
            ]
            for w2, l2, dz in [(w - 7, length - 7, -3.5), (w - 7, length - 7, 0.4), (w - 9, length - 9, 1.3)]
        ]
        skin("CentreTunnelLiner", bottom, c.black)

    well("Stowage", -30, 211, 36, 107, 28, 91, 41)
    well("BrakeWell", 33, 211, 28, 107, 19, 97, 55)
    well("RearPocket", 0, 412, 62, 95, 52, 66, 34)

    # Return panel facing the rear bench with a tilting bin and thumb recess.
    for tag, mat, profile in [
        (
            "End",
            plastic,
            [
                (473, 63, 282, 413),
                (496, 70, 292, 428),
                (507, 71, 303, 428),
                (515, 69, 311, 424),
                (522, 63, 315, 413),
                (527, 59, 321, 395),
                (526, 51, 330, 380),
            ],
        ),
        ("EndSeam", c.black, [(520, 59, 322, 409), (526, 60, 322, 408), (529, 58, 324, 407)]),
        (
            "Bin",
            plastic,
            [
                (528, 58, 324, 406),
                (531, 57, 325, 405),
                (534, 53, 327, 403),
                (536, 48, 332, 396),
                (537, 28, 345, 386),
            ],
        ),
        (
            "BinGrip",
            c.black,
            [(531, 26, 374, 394), (537, 29, 374, 393), (539, 27, 375, 392), (541, 21, 379, 391)],
        ),
    ]:
        skin(
            "CentreTunnelRear" + tag,
            [
                [
                    (
                        w * _rounded(cos(tau * i / 48), 0.35),
                        y,
                        lo + (hi - lo) * (0.5 + 0.5 * _rounded(sin(tau * i / 48), 0.37)),
                    )
                    for i in range(48)
                ]
                for y, w, lo, hi in sample(profile)
            ],
            mat,
            (0, 526, 324),
        )
    # Concealed vertical returns keep the rear of the tunnel closed even when isolated.
    skin(
        "CentreTunnelBacking",
        [
            [
                (
                    w * _rounded(cos(tau * i / 48), 0.28),
                    y,
                    low + (high - low) * (0.5 + 0.5 * _rounded(sin(tau * i / 48), 0.26)),
                )
                for i in range(48)
            ]
            for y, w, low, high in sample(
                [
                    (-535, 99, 331, 377),
                    (-405, 101, 288, 399),
                    (-278, 94, 283, 408),
                    (-129, 87, 281, 414),
                    (-33, 80, 281, 408),
                    (26, 76, 281, 387),
                    (86, 76, 281, 372),
                    (147, 77, 281, 362),
                    (261, 77, 281, 363),
                    (391, 76, 281, 360),
                    (453, 73, 283, 351),
                    (479, 71, 284, 345),
                    (499, 67, 294, 337),
                    (509, 59, 310, 333),
                ]
            )
        ],
        c.black,
    )
    # Tapered flexible gaiter, recessed stitching, grip and push-button on one pivot.
    rows = []
    for y, w, h, z in sample(
        [
            (124, 12, 10, 461),
            (133, 14, 13, 461),
            (155, 15, 19, 458),
            (191, 17, 26, 451),
            (237, 19, 29, 443),
            (264, 19, 26, 436),
            (285, 18, 18, 432),
            (299, 12, 9, 425),
        ]
    ):
        row = []
        for i in range(48):
            a = tau * i / 48
            fold = sin((y - 124) * 0.18 + 1.2 * sin(3 * a)) * 1.65 * sin((y - 124) * 0.0179)
            row.append((33 + (w + fold) * _rounded(cos(a), 0.73), y, z + (h + fold) * _rounded(sin(a), 0.62)))
        rows.append(row)
    skin("ParkingBrakeGaiter", rows, c.leather, brake_pivot)
    grip = [
        (-19, 10, 490),
        (-16, 14, 490),
        (-8, 15.2, 489),
        (21, 15.8, 484),
        (59, 15.5, 478),
        (112, 15.6, 470),
        (123, 16.3, 468),
        (128, 15, 467),
        (131, 14, 466),
    ]
    for name, profile, mat in [
        ("Grip", grip, c.leather),
        ("Ring", [(124, 15.7, 468), (125, 16.8, 468), (128, 16.9, 467.5), (129, 15.7, 467)], c.black),
        ("Button", [(-31, 5, 492), (-30, 7, 492), (-28, 7.3, 492), (-17, 7.3, 490)], c.alloy),
    ]:
        skin(
            "ParkingBrake" + name,
            [
                [(33 + w * cos(tau * i / 40), y, z + w * sin(tau * i / 40)) for i in range(40)]
                for y, w, z in sample(profile)
            ],
            mat,
            brake_pivot,
        )
    seam("ParkingBrakePiping", [(33 + w, y, z) for y, w, z in sample(grip)], 0.45, thread, brake_pivot)

    # Pivoting centre armrest. Moulded hinge foot, separate shell, joint and cushion.
    c.upholstery(
        "ArmrestFoot",
        [
            (0, 0.001 * y, 0.001 * z, 0.001 * w, 0.001 * d)
            for y, z, w, d in sample(
                [
                    (405, 423, 45, 56),
                    (404, 458, 49, 60),
                    (407, 477, 47, 58),
                    (412, 498, 40, 47),
                    (417, 520, 39, 43),
                    (418, 540, 36, 37),
                ]
            )
        ],
        c.black,
    )
    for label, path, mat in [
        (
            "Bucket",
            [
                (179, 35, 550, 544),
                (192, 57, 554, 521),
                (214, 66, 553, 512),
                (289, 70, 550, 507),
                (378, 69, 546, 501),
                (434, 64, 544, 500),
                (455, 55, 541, 515),
                (461, 41, 536, 529),
            ],
            plastic,
        ),
        (
            "Lid",
            [
                (176, 24, 555, 551),
                (177, 43, 568, 550),
                (183, 56, 577, 550),
                (205, 66, 586, 549),
                (276, 70, 593, 546),
                (356, 70, 591, 544),
                (419, 67, 585, 542),
                (451, 56, 576, 539),
                (461, 40, 562, 538),
                (462, 34, 550, 538),
            ],
            c.trim,
        ),
    ]:
        skin(
            "Armrest" + label,
            [
                [
                    (
                        w * _rounded(cos(tau * i / 48), 0.54),
                        y,
                        low + (high - low) * (0.5 + 0.5 * _rounded(sin(tau * i / 48), 0.6)),
                    )
                    for i in range(48)
                ]
                for y, w, high, low in sample(path)
            ],
            mat,
            arm_pivot,
        )
    for j in range(2):
        rim = [
            (0, 179, 552),
            (30, 179, 552),
            (49, 184, 552),
            (60, 193, 551),
            (65, 210, 550),
            (67, 240, 548),
            (68, 300, 546),
            (67, 370, 545),
            (65, 411, 543),
            (60, 438, 542),
            (54, 452, 541),
            (38, 460, 540),
            (0, 461, 540),
        ]
        seam("ArmrestLip", [(x * (-1 if j else 1), y, z) for x, y, z in sample(rim)], 0.87, c.black, arm_pivot)
    skin(
        "ArmrestLatch",
        [
            [
                (w * _rounded(cos(tau * i / 32), 0.49), y, z + h * _rounded(sin(tau * i / 32), 0.47))
                for i in range(32)
            ]
            for y, w, h, z in sample(
                [(172, 12, 3, 548), (173, 21, 5, 548), (175, 23, 6, 548), (180, 23, 6, 548), (186, 20, 4, 548)]
            )
        ],
        c.black,
        arm_pivot,
    )
    return c.parts
