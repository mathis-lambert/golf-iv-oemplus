"""Static Golf 1J front struts and separated rear dampers and springs."""

from math import sin, cos, tau
from wheel_mesh import Mesh, tube


def spring(center, radius, length, turns, steel):
    points = []
    for i in range(16 * turns + 1):
        u = i / (16 * turns)
        # Tighten the last half-coil at the rubber end stops.
        r = radius * (0.86 + 0.14 * min(1, 10 * u, 10 * (1 - u)))
        h = length * (u - 0.03 * sin(tau * u))
        x, y, z = center
        points.append((x + r * cos(tau * turns * u), y + r * sin(tau * turns * u), z + h, 6.6))
    mesh = Mesh()
    tube(mesh, points, 8)
    return mesh.object("Spring", steel)


def strut(front, enamel, steel, black, chrome):
    shock = Mesh()
    bellows = Mesh()
    piston = Mesh()
    base = Mesh()
    sx, sy, sz = (-193, 0, 131) if front else (-230, -92, 25)
    top = 330 if front else 225
    radius = 66 if front else 62
    # The rear shock is in front view behind the axle, separate from the spring.
    x, y = (sx, sy) if front else (-171, 64)
    tube(
        shock,
        [
            (x, y, -58, 18),
            (x, y, -51, 24),
            (x, y, 138, 24),
            (x, y, 141, 25),
            (x, y, 145, 25),
            (x, y, 150, 22),
        ],
        16,
    )
    tube(piston, [(x, y, 148, 11), (x, y, top + 14, 11)], 12)
    path = [(x, y, 163, 23), (x, y, 167, 25)]
    for j in range(8):
        path.extend([(x, y, 168 + 6 * j, 28), (x, y, 171 + 6 * j, 23)])
    path.append((x, y, 218, 23))
    tube(bellows, path, 12)
    for h, sign in ((sz, 1), (top, -1)):
        tube(
            base,
            [
                (sx, sy, h - sign * 9, 34),
                (sx, sy, h - sign * 3, radius + 4),
                (sx, sy, h, radius + 7),
                (sx, sy, h + sign * 3, radius + 4),
            ],
            20,
        )
    if not front:
        tube(base, [(x, y, top - 5, 24), (x, y, top + 8, 28)], 14)
    return [
        shock.object("Damper", enamel),
        piston.object("DamperRod", chrome),
        bellows.object("Bellows", black),
        base.object("SpringSeat", steel),
        spring((sx, sy, sz + 7), radius - 5, top - sz - 14, 6, enamel),
    ]


def knuckle(front, mat):
    mesh = Mesh()
    mesh.turn([(28, 19), (38, 17), (46, 10), (47, -17), (41, -24), (40, -67), (34, -75)], 24, caps=True)
    mesh.turn([(29, -73), (37, -87), (37, -96), (34, -101)], 20, caps=True)
    for sign in (-1, 1):
        tube(
            mesh,
            [
                (-39, 17, 13 * sign, 21),
                (-39, 50, 37 * sign, 15),
                (-35, 88 if front else 66, sign * (58 if front else 40), 12),
            ],
            10,
        )
    if front:
        tube(mesh, [(-67, 0, -13, 28), (-114, 0, -2, 31), (-179, 0, 9, 38)], 14)
        tube(mesh, [(-103, 0, -4, 25), (-118, 0, -39, 19), (-135, 0, -85, 17)], 10)
    else:
        tube(mesh, [(-95, 0, 0, 32), (-151, 0, -11, 28), (-180, 50, -40, 24)], 14)
    return mesh.object("Knuckle", mat)


def arms(front, mat):
    mesh = Mesh()
    if front:
        for i in (-1, 1):
            tube(
                mesh,
                [
                    (-136, 0, -90, 18),
                    (-183, i * 20, -94, 22),
                    (-265, i * 74, -109, 20),
                    (-359, i * 151, -120, 23),
                ],
                10,
            )
        tube(mesh, [(-262, -76, -109, 17), (-283, 0, -108, 20), (-280, 88, -109, 16)], 8)
        tube(mesh, [(-169, 0, -3, 19), (-207, 0, 0, 24), (-228, 0, 1, 16), (-395, 0, -4, 14)], 10)
    else:
        tube(
            mesh,
            [
                (-166, 51, -42, 21),
                (-177, 7, -44, 31),
                (-210, -95, -20, 32),
                (-221, -234, -31, 30),
                (-231, -327, -43, 26),
            ],
            12,
        )
        tube(mesh, [(-218, -93, -20, 26), (-230, -93, 19, 30)], 12)
        tube(mesh, [(-211, -212, -32, 23), (-360, -212, -43, 32)], 12)
    return mesh.object("Arm", mat)


def build(axle, enamel, steel, black, chrome):
    front = axle == 0
    return [knuckle(front, steel), arms(front, enamel)] + strut(front, enamel, steel, black, chrome)
