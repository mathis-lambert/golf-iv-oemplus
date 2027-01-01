"""Golf IV left-hand-drive dashboard. Model in millimetres, +X towards driver.

The main pad is one continuous swept skin. Reliefs on the passenger panel,
the glovebox and the bezels share the same section instead of flat plates.
"""

from math import cos, sin, tau, pi, exp, hypot, copysign

import bpy
import vents
import bmesh
import sculpt
import insert
from mathutils import Vector

from finishes import grain


def _smooth(a, b, x):
    t = min(1.0, max(0.0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


def _signed(x, power):
    return copysign(abs(x) ** power, x)


def _round_distance(u, v, w, h, r):
    a, b = abs(u) - w + r, abs(v) - h + r
    return hypot(max(a, 0), max(b, 0)) + min(max(a, b), 0) - r


def _sweep(x):
    # Plan view. Both ends curl towards the door cards and the stack flares.
    return 18 * (1 - _smooth(102, 185, abs(x)))


def _deck(x, z):
    shoulder = 10 * (x / 682) ** 2 + 11 * _smooth(118, 500, abs(x))
    return z - shoulder * _smooth(881, 936, z)


def _face(x, z):
    return -427 + _sweep(x) - 0.00043 * (z - 814) ** 2 - 0.002 * max(z - 855, 0) ** 2


def _lower(x, z):
    return -427 + _sweep(x) - 0.00034 * (z - 765) ** 2 - max(0, 570 - z) * 0.34


def _round_path(x, z, w, h, r, n=10, follow=False):
    path = []
    for k, (dx, dz) in enumerate(((1, 1), (-1, 1), (-1, -1), (1, -1))):
        for j in range(n + 1):
            a = (k + j / n) * pi / 2
            path.append((x + (w / 2 - r) * dx + r * cos(a), z + (h / 2 - r) * dz + r * sin(a)))
        if follow:
            u, v = path[-1]
            along = k % 2 == 0
            steps = 36 if along else 20
            du = -dx * (w - 2 * r) / steps if along else 0
            dv = -dz * (h - 2 * r) / steps if not along else 0
            path.extend((u + du * i, v + dv * i) for i in range(1, steps))
    return path


class _Dashboard:
    def __init__(self, material):
        self.parts = []
        self.markings = []
        self.pad = material("Dash_FinePebble", (0.025, 0.026, 0.027), 0.015, 0.53)
        self.lower = material("Dash_KneeTrim", (0.018, 0.019, 0.020), 0.025, 0.48)
        self.vent = material("Dash_Graphite", (0.016, 0.017, 0.019), 0.04, 0.36)
        self.fin = material("Dash_Vane", (0.023, 0.024, 0.026), 0.025, 0.39)
        self.gap = material("Dash_Shadow", (0.0015, 0.0016, 0.0019), 0.005, 0.68)
        self.ink = material("Dash_Legend", (0.69, 0.7, 0.68), 0, 0.41)
        self.key = material("Dash_Key", (0.18, 0.19, 0.2), 0.84, 0.29)

        for mat, scale, amount in [(self.pad, 685, 0.48), (self.lower, 715, 0.43), (self.vent, 1400, 0.19)]:
            p = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
            grain(mat, scale, amount, 0.00032, p.inputs["Normal"])
            p.inputs["Sheen Weight"].default_value = 0.12 if mat == self.pad else 0.046

    def mesh(self, tag, points, faces, mat, pivot=None, reverse=False, closed=False):
        data = bpy.data.meshes.new("Dash_" + tag)
        origin = Vector(pivot or points[0])
        data.from_pydata(
            [(Vector(p) - origin) * 0.001 for p in points], [], [f[::-1] for f in faces] if reverse else faces
        )
        if closed:
            bm = bmesh.new()
            bm.from_mesh(data)
            bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
            bm.to_mesh(data)
            bm.free()
        data.materials.append(mat)
        data.polygons.foreach_set("use_smooth", [True] * len(data.polygons))
        data.update()
        obj = bpy.data.objects.new("Cabin_Dash" + tag, data)
        obj.location = origin * 0.001
        bpy.context.collection.objects.link(obj)
        self.parts.append(obj)
        return obj

    def grid(self, tag, rows, mat, wrap=False, caps=False, pivot=None, reverse=False, cap_split=None):
        n = len(rows[0])
        points = [p for row in rows for p in row]
        faces = []
        for i in range(len(rows) - 1):
            for j in range(n if wrap else n - 1):
                a = i * n + j
                b = i * n + (j + 1) % n
                faces.append((a, a + n, b + n, b))
        if caps:
            for start in (0, len(points) - n):
                rim = tuple(range(start, start + n))
                if cap_split is None:
                    faces.append(rim)
                else:
                    a, b = cap_split
                    faces.extend((rim[a : b + 1], rim[b:] + rim[: a + 1]))
        return self.mesh(tag, points, faces, mat, pivot, reverse, caps)

    def surround(self, tag, cx, cz, w, h, r, profile, depth, mat, skew=0):
        rows = []
        for inset, offset in profile:
            path = _round_path(cx, cz, w - 2 * inset, h - 2 * inset, max(0.45, r - inset), follow=True)
            rows.append([(x + skew * (z - cz), depth(x, z) + offset, z) for x, z in path])
        return self.grid(tag, rows, mat, wrap=True)

    def panel(self, tag, cx, cz, w, h, r, depth, mat, res=(48, 16), skew=0):
        rows = []
        for j in range(res[1] + 1):
            z = cz + h * (j / res[1] - 0.5)
            v = max(0, abs(z - cz) - h / 2 + r)
            width = w / 2 - r + max(0, r * r - v * v) ** 0.5
            row = []
            for i in range(res[0] + 1):
                x = cx + width * (2 * i / res[0] - 1)
                row.append((x + skew * (z - cz), depth(x, z), z))
            rows.append(row)
        return self.grid(tag, rows, mat)

    def button(self, tag, x, z, w, h, r, y, depth, mat):
        rows = []
        bevel = min(r * 0.55, depth * 0.34)
        for t, offset in [
            (bevel, -depth),
            (0, -depth + bevel),
            (0, -bevel),
            (0.24 * bevel, -0.28 * bevel),
            (bevel, 0),
            (bevel + 0.2, 0),
        ]:
            rows.append(
                [(a, y + offset, b) for a, b in _round_path(x, z, w - 2 * t, h - 2 * t, max(0.16, r - t), 5)]
            )
        return self.grid(tag, rows, mat, True, True, pivot=(x, y - depth / 2, z))

    def crown(self):
        rows = []
        slices = [-683, -682, -679, -674] + list(range(-670, 671, 5)) + [674, 679, 682, 683]
        for x in slices:
            end = _smooth(659, 685, abs(x))
            # A shallow swell under the instrument arch flows into both cheeks.
            brow = exp(-(((x - 320) / 154) ** 4))
            lift = 7 * brow
            profile = [(-798, 496), (-673, 479), (-566, 492)]
            for z in [516, 538, 564, 601, 655, 700, 742, 759, 762]:
                profile.append((_lower(x, z) - 4, z))
            profile.extend([(_face(x, 763) - 3, 763), (_face(x, 765), 765)])
            for z in range(769, 891, 4):
                profile.append((_face(x, z), z))
            profile += [
                (-441 + _sweep(x), 894),
                (-446 + _sweep(x), 900),
                (-455 + _sweep(x), 906 + lift * 0.08),
                (-470 + _sweep(x), 911 + lift * 0.21),
                (-493 + _sweep(x), 915 + lift * 0.38),
                (-520 + _sweep(x), 918 + lift * 0.56),
                (-553 + _sweep(x), 921 + lift * 0.75),
                (-588 + _sweep(x), 923 + lift * 0.89),
                (-628, 925 + lift),
                (-670, 927 + lift * 0.84),
                (-715, 929 + lift * 0.5),
                (-761, 931 + lift * 0.18),
                (-797, 933),
                (-837, 934),
                (-853, 930),
                (-863, 919),
                (-861, 835),
                (-846, 640),
            ]
            # Recess the hidden corner behind each A-pillar to leave room for
            # the door's folded leading edge at full travel.
            inset = copysign(43 * _smooth(574, 683, abs(x)), x)
            rows.append(
                [
                    (x - inset * _smooth(-605, -672, y), y - 8 * end, _deck(x, z) - end * 10)
                    for y, z in profile
                ]
            )
        vents.form_sockets(rows, slices, next(i for i, (_, z) in enumerate(profile) if z == 837))
        # Constrain the cap diagonals to the bend so neither side of the
        # non-planar end cap can cut back through the door at full travel.
        fold = min(range(len(profile)), key=lambda i: abs(profile[i][0] + 670))
        self.grid("UpperSkin", rows, self.pad, True, True, cap_split=(1, fold))
        # Thin shadow break at the change of plastics, consistent around both sides.
        for hand in (-1, 1):
            rows = []
            for i in range(101):
                x = hand * (108 + i * 5.61)
                rows.append(
                    [
                        (x, _face(x, 764) + dy, z)
                        for dy, z in [(-7, 758), (-1, 759), (0, 761), (-0.2, 764), (-6, 765)]
                    ]
                )
            self.grid("PartingLine", rows, self.gap, True, True)

    def stack(self):
        # The crown rolls around the raised double vent rather than meeting
        # the audio stack on a sharp vertical edge. The sides tuck below it.
        def lip(x, z):
            return -403.5 - 0.084 * (z - 835) - 0.00019 * x * x - 14 * _smooth(880, 908, z)

        self.surround(
            "StackCove",
            0,
            809.5,
            272,
            142,
            28,
            [
                (0, -69),
                (2, -39),
                (6, -24),
                (9, -14),
                (13, -7),
                (16, -3.7),
                (19, -1.7),
                (22, -0.8),
                (24, -1.7),
                (25, -4),
                (26, -31),
            ],
            lip,
            self.pad,
        )
        self.surround(
            "StackEdge",
            0,
            813.5,
            226,
            103,
            12,
            [(0, -28), (0.9, -4), (1.6, -2), (3, -1), (6, -2), (6.5, -8), (7, -27)],
            lip,
            self.gap,
        )

    def passenger(self):
        cx = -323
        # SRS door follows the steep roll of the fascia.
        self.surround(
            "BagSeam",
            cx,
            841,
            372,
            113,
            15,
            [(0, -8), (0, 0.2), (0.5, 1.3), (1.6, 1.1), (2, 0.1)],
            _face,
            self.gap,
            -0.035,
        )
        self.surround(
            "BagEdge",
            cx,
            841,
            368.2,
            109,
            13,
            [(0, 0.2), (0.8, 1.5), (2, 2.4), (4, 2.45)],
            _face,
            self.pad,
            -0.035,
        )
        self.panel(
            "BagCover", cx, 841, 361.1, 101.9, 8.6, lambda x, z: _face(x, z) + 2.45, self.pad, (62, 32), -0.035
        )
        self.button("AirbagPlaque", -459, 808, 35, 8.6, 3, _face(-459, 808) + 5.5, 3, self.vent)
        # Embossed lettering on the passenger cover, converted to geometry.
        letters = bpy.data.curves.new("BadgeLetters", "FONT")
        letters.body = "AIRBAG"
        letters.align_x = "CENTER"
        letters.align_y = "CENTER"
        letters.size = 0.006
        letters.extrude = 0.00008
        letters.resolution_u = 3
        tmp = bpy.data.objects.new("DashLetters", letters)
        bpy.context.collection.objects.link(tmp)
        dg = bpy.context.evaluated_depsgraph_get()
        data = bpy.data.meshes.new_from_object(tmp.evaluated_get(dg))
        bpy.data.objects.remove(tmp, do_unlink=True)
        bpy.data.curves.remove(letters)
        data.materials.append(self.key)
        obj = bpy.data.objects.new("Cabin_DashEmboss", data)
        obj.location = (-0.459, (_face(-459, 808) + 5.56) * 0.001, 0.808)
        obj.rotation_euler = (pi / 2, 0, pi)
        bpy.context.collection.objects.link(obj)
        self.parts.append(obj)

        # Deep lower knee panel and shaped glovebox lid with a recessed central pull.
        def base(x, z):
            return _lower(x, z) + 2.5 + 2 * (1 - ((x + 354) / 223) ** 2)

        def door(x, z):
            cavity = _round_distance(x + 389, z - 686, 54, 16, 7)
            return base(x, z) + 1.85 - 8.8 * (1 - _smooth(-7, 4, cavity))

        self.surround(
            "GloveGap",
            -354,
            644,
            432,
            221,
            26,
            [(0, -23), (0.4, -6), (1, 0.2), (5, 1.3), (9, 0.5)],
            base,
            self.gap,
        )
        self.surround(
            "GloveBead",
            -354,
            644,
            426,
            215,
            22,
            [(0, -4), (0.4, 0.1), (1, 1.3), (3, 1.85), (6, 1.85)],
            base,
            self.lower,
        )
        self.panel("GloveDoor", -354, 644, 415, 204, 15.7, door, self.lower, (102, 76))
        self.panel("PullRecess", -389, 686, 96, 24, 7, lambda x, z: base(x, z) - 1.4, self.gap)
        self.surround(
            "GloveLatch", -389, 696, 101, 16, 5, [(0, -6), (0.2, 3), (1.2, 6), (3, 7)], base, self.vent
        )
        self.panel("GloveLatchFace", -389, 696, 95, 10, 3, lambda x, z: base(x, z) + 7, self.vent)
        y = base(-389, 696)
        self.disc("GloveLock", -389, 696, [(7, y + 6.6), (6, y + 8.8), (0.1, y + 8.8)], self.key)
        self.button("LockSlot", -389, 696, 1.25, 8, 0.52, y + 9.1, 1, self.gap)
        # Broad low return into the footwell.
        for x, w in [(-625, 107), (-123, 26), (339, 417), (614, 124)]:
            self.panel("KneePad", x, 646, w, 224, 12, lambda u, z: _lower(u, z) + 0.3, self.lower)

    def disc(self, name, cx, cz, profile, mat, knurl=False):
        rows = []
        for r, y in profile:
            ring = []
            for j in range(144):
                a = j * tau / 144
                radius = r + (0.21 if knurl and j % 2 == 1 and r > 19 else 0)
                ring.append((cx + radius * cos(a), y, cz + radius * sin(a)))
            rows.append(ring)
        self.grid(name, rows, mat, wrap=True, pivot=(cx, profile[0][1], cz))

    def stroke(self, points, y, width=0.64):
        for (x, z), (u, v) in zip(points, points[1:]):
            scale = width * 0.5 / max(hypot(u - x, v - z), 0.001)
            dx, dz = (u - x) * scale, (v - z) * scale
            self.markings.extend(
                [
                    (x - dx - dz, y, z - dz + dx),
                    (u + dx - dz, y, v + dz + dx),
                    (u + dx + dz, y, v + dz - dx),
                    (x - dx + dz, y, z - dz - dx),
                ]
            )

    def lighting(self):
        # The lower switch pack sits directly underneath the driver's grille.
        # Its circular collar drops below the straight lower edge of the pack.
        x, z = 582, 744
        start = len(self.parts)
        self.disc(
            "SwitchSkirt",
            x,
            z,
            [(44, -430), (44, -403), (43, -400), (41, -398.4), (38, -398.4), (37, -400)],
            self.lower,
        )
        # Sweep the top lip forward to match the tilted bezel. Subdivide the
        # broad face so it follows the pad's transverse curve after fitting.
        rows = []
        for d, y in [
            (0, -422),
            (0, -405),
            (0.25, -404),
            (1, -403),
            (2, -402.5),
            (4, -402.5),
            (9, -402.5),
            (18, -402.5),
            (27, -402.5),
            (36, -402.5),
        ]:
            row = []
            for u, v in _round_path(598, 756, 128 - 2 * d, 74 - 2 * d, max(0.5, 7.5 - d), follow=True):
                edge = vents.side_point(1, u - 598, 0, -40).y
                row.append((u, y + _smooth(767, 792, v) * (edge + 421.5), v))
            rows.append(row)
        self.grid("LightBracket", rows, self.lower, True, True)
        self.disc("SwitchRecess", x, z, [(39, -419), (37, -404), (35, -399), (32, -397), (22, -397)], self.gap)
        self.disc(
            "SwitchRing", x, z, [(35, -400), (34, -396), (33, -395.2), (24, -395.2), (23, -397)], self.fin
        )
        self.disc(
            "LightSwitch",
            x,
            z,
            [(22, -399), (22, -391), (21, -385), (19, -382), (14, -381), (0.1, -381)],
            self.vent,
            True,
        )
        # Raised thumb grip, slightly conical ends, index on the upper left.
        rows = []
        a = 0.72
        for length, w, y in [
            (-21, 2, -379),
            (-19, 5, -376),
            (-14, 6, -372),
            (0, 6, -370),
            (14, 6, -372),
            (19, 5, -376),
            (21, 2, -379),
        ]:
            center = (y - 384) / 2
            rows.append(
                [
                    (
                        x + length * sin(a) + w * cos(t) * cos(a),
                        center + (y - center) * _signed(sin(t), 0.67),
                        z + length * cos(a) - w * cos(t) * sin(a),
                    )
                    for t in (j * tau / 24 for j in range(24))
                ]
            )
        self.grid("SwitchGrip", rows, self.vent, True, True)
        self.stroke([(x + sin(a) * t, z + cos(a) * t) for t in [12, 16]], -371, 1.4)
        self.stroke(
            [(x + 19 + 2.1 * cos(k * tau / 20), z + 21 + 3.1 * sin(k * tau / 20)) for k in range(21)],
            -395,
            0.82,
        )
        for hand in [-1, 1]:
            self.stroke(
                [
                    (x + hand * 1.1, z + 26),
                    (x + hand * 2.6, z + 26),
                    (x + hand * 3.4, z + 29),
                    (x + hand * 2.6, z + 32),
                    (x + hand * 1.1, z + 32),
                    (x + hand * 1.1, z + 26),
                ],
                -395,
                0.57,
            )
            for i in (-1, 0, 1):
                self.stroke(
                    [(x + hand * 4.4, z + 29 + 1.6 * i), (x + hand * 6.4, z + 29 + 2.7 * i)], -395, 0.55
                )
        for u, v in [(x - 20, z + 20), (x + 28, z + 2), (x + 23, z - 15)]:
            self.stroke(
                [(u, v - 3), (u + 3, v - 3), (u + 5, v), (u + 3, v + 3), (u, v + 3), (u, v - 3)], -395, 0.74
            )
            for i in (-1, 0, 1):
                self.stroke([(u - 1.6, v + 2 * i), (u - 5, v + 2 * i - 1.4)], -395, 0.58)
        for cx in (633, 650):
            self.button("AdjusterSeat", cx, 747, 16.8, 42, 3.8, -400, 14, self.gap)
            self.button("Adjuster", cx, 747, 13.7, 35, 3.5, -397, 9, self.fin)
            for j in range(-6, 7):
                self.button(
                    "AdjusterGrip",
                    cx,
                    747 + 2.25 * j,
                    12,
                    0.93,
                    0.36,
                    -396.5,
                    1.8,
                    self.ink if j == 1 else self.vent,
                )
        self.mesh(
            "LightSymbols",
            self.markings,
            [tuple(range(i, i + 4)) for i in range(0, len(self.markings), 4)],
            self.ink,
        )
        for part in self.parts[start:]:
            part.location.y -= 0.018

    def windscreen(self):
        # Recessed defroster throat. Follow the windscreen base transversely.
        for side in (-1, 1):
            for k in range(3):
                rows = []
                for i in range(65):
                    x = side * (8 + i * 7.6)
                    y = -790 + k * 8 + 0.00016 * x * x
                    z = 932.7 - 0.036 * (y + 790) - 11 * _smooth(118, 500, abs(x)) - 10 * (x / 682) ** 2 + 1.2
                    rows.append(
                        [
                            (x, y + dy, z + dz)
                            for dy, dz in [(-2, -5), (-2.5, -0.4), (-2, 0), (2, 0), (2.5, -0.4), (2, -5)]
                        ]
                    )
                self.grid("ScreenSlot", rows, self.gap, True, True)


def build(material, box):
    dash = _Dashboard(material)
    dash.crown()
    insert.arch(dash)
    dash.stack()
    dash.passenger()
    vents.side(dash, -1)
    vents.side(dash, 1)
    dash.lighting()
    dash.windscreen()
    bpy.context.view_layer.update()
    for obj in dash.parts:
        sculpt.fit(obj)
    return dash.parts
