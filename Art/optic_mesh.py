"""Small mesh builders for the Golf 1J lights. Local units are millimetres."""

from math import cos, sin, tau

import bpy


class Geometry:
    """Shared vertices within each grid. Separate grids preserve optical creases."""

    def __init__(self):
        self.vertices = []
        self.faces = []
        self.smooth = []

    def grid(self, cols, rows, sample, *, smooth=False, loop=False):
        stride = cols if loop else cols + 1
        for row in range(rows + 1):
            start = len(self.vertices)
            for col in range(stride):
                self.vertices.append(sample(col, row))
            if row:
                for col in range(cols):
                    a, b = start + col, start + (col + 1) % stride
                    self.faces.append((a - stride, b - stride, b, a))
                    self.smooth.append(smooth)

    def lathe(self, profile, sample, steps=48, smooth=True):
        """Profile from axis to lip, around a horizontal optical axis."""
        base = len(self.faces)
        self.grid(
            steps,
            len(profile) - 1,
            lambda i, j: sample(*profile[j], tau * i / steps),
            smooth=smooth,
            loop=True,
        )
        for k in range(base, len(self.faces)):
            self.faces[k] = self.faces[k][::-1]
        # Close the small axis ring without coincident poles.
        if profile[0][0] <= 0.1:
            root = len(self.vertices) - steps * len(profile)
            self.faces.append(tuple(range(root, root + steps)))
            self.smooth.append(smooth)

    def spindle(self, x, y, z, profile, steps=24, smooth=True):
        self.lathe(profile, lambda r, d, a: (x + r * cos(a), y + d, z + r * sin(a)), steps, smooth)

    def finish(self, name, mat, side, rear=False, *, lateral=False):
        # Front looks down -Y, rear down +Y. Repeaters look out along X.
        if lateral:
            points = [(side * -y / 1000, x / 1000, z / 1000) for x, y, z in self.vertices]
        else:
            points = [(side * x / 1000, (-y if rear else y) / 1000, z / 1000) for x, y, z in self.vertices]
        mesh = bpy.data.meshes.new(name + "Surface")
        faces = [f[::-1] for f in self.faces] if (side < 0) != rear else self.faces
        mesh.from_pydata(points, [], faces)
        mesh.polygons.foreach_set("use_smooth", self.smooth)
        mesh.materials.append(mat)
        mesh.update()
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.collection.objects.link(obj)
        return obj


def cubic(knots, u):
    """Catmull-Rom interpolation through measured cover stations, unit knot spacing."""
    i = max(0, min(len(knots) - 2, int(u)))
    t = u - i
    a = knots[max(i - 1, 0)]
    b, c = knots[i : i + 2]
    d = knots[min(i + 2, len(knots) - 1)]
    return tuple(
        q + 0.5 * t * (r - p + t * (2 * p - 5 * q + 4 * r - s + t * (3 * (q - r) + s - p)))
        for p, q, r, s in zip(a, b, c, d)
    )


class Unit:
    """One block, in a local installation frame. Individual bulb bindings survive USD export."""

    def __init__(self, label, side, palette, *, rear=False, lateral=False):
        self.prefix = label + "_"
        self.side = side
        self.m = palette
        self.rear = rear
        self.lateral = lateral
        self.parts = []
        self.sockets, self.capsules = Geometry(), Geometry()

    def add(self, name, g, mat):
        obj = g.finish(self.prefix + name, mat, self.side, self.rear, lateral=self.lateral)
        self.parts.append(obj)
        return obj

    def bulb(self, channel, x, y, z, radius, length, *, amber=False):
        # Socket datum y = reflector floor. Pinched quartz halogens, round P/R glass bulbs.
        base = min(radius * 1.15, 8)
        self.sockets.spindle(
            x,
            y,
            z,
            [
                (0.1, -5.3),
                (base - 0.7, -5.3),
                (base, -5),
                (base, -1.8),
                (base + 2.5, -1.8),
                (base + 3, -1.2),
                (base + 3, 1.2),
                (base, 1.2),
                (base, 5),
                (0.1, 5),
            ],
            20,
        )
        if radius >= 8:
            profile = [
                (0.01, 1),
                (0.48, 0.966),
                (0.80, 0.88),
                (0.98, 0.745),
                (1, 0.62),
                (0.94, 0.50),
                (0.66, 0.32),
                (0.59, 0.25),
                (0.59, 0.08),
            ]
        else:
            profile = [
                (0.01, 1),
                (0.55, 0.973),
                (0.90, 0.91),
                (1, 0.84),
                (1, 0.42),
                (0.93, 0.35),
                (0.76, 0.28),
                (0.76, 0.10),
            ]
        glass = Geometry() if amber else self.capsules
        glass.spindle(x, y, z, [(r * radius, -d * length) for r, d in profile], 24)
        if amber:
            self.add(channel + "AmberCover", glass, self.m.amber)
        # Tungsten coil and the two electrode legs stay dimensional at inspection scale.
        coil = Geometry()
        centre = y - length * 0.63
        span = min(3.6, radius * 0.57)
        for s in (-1, 1):
            self.sockets.spindle(x + s * span, 0, z, [(0.28, centre), (0.28, y - 4.8)], 6)

        def helix(i, j):
            a = tau * i / 6
            b = tau * j / 6
            r = 0.70 + 0.29 * cos(a)
            return x + span * (j / 27 - 1) + 0.29 * sin(a), centre + r * sin(b), z + r * cos(b)

        coil.grid(6, 54, helix, loop=True, smooth=True)
        self.add(channel + "_Bulb", coil, self.m.tungsten)

    def complete(self):
        if self.sockets.faces:
            self.add("RepeaterSocket" if self.lateral else "Sockets", self.sockets, self.m.metal)
        if self.capsules.faces:
            self.add("CapsulesCover", self.capsules, self.m.glass)
        return self.parts
