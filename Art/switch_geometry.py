"""Ruled surfaces and outlines shared by the console switches. Units in mm."""

from math import cos, sin, pi, hypot
from mathutils import Vector


def face(x, depth, z):
    return Vector((-x, -385 - 0.00022 * x * x - 0.085 * z + depth, 784.5 + z)) * 0.001


def outline(width, height, outside, inside, hand, x=0, bow=0):
    """The short sides of the thumb recess bulge out between the corners."""
    path = []
    for i, (sx, sz) in enumerate(((1, 1), (-1, 1), (-1, -1), (1, -1))):
        r = outside if sx == hand else inside
        for k in range(9):
            a = (i + k / 8) * pi / 2
            u = sx * (width / 2 - r) + r * cos(a)
            v = sz * (height / 2 - r) + r * sin(a)
            path.append((x + u, v))
        for j in range(1, 12):
            t = j / 12
            if i % 2:
                path.append((x + u + sx * bow * 4 * t * (1 - t), v - sz * t * (height - 2 * r)))
            else:
                path.append((x + u - sx * t * (width - outside - inside), v))
    return path


def stroke(paths, point, width):
    """Lay the thin paint directly on its ruled or cylindrical substrate."""
    vertices, faces = [], []
    for path in paths:
        for i, (u, v) in enumerate(path):
            a, b = path[max(i - 1, 0)]
            c, d = path[min(i + 1, len(path) - 1)]
            scale = width / (2 * hypot(c - a, d - b))
            du, dv = (b - d) * scale, (c - a) * scale
            n = len(vertices)
            vertices.extend((point(u + du, v + dv), point(u - du, v - dv)))
            if i:
                faces.append((n - 2, n - 1, n + 1, n))
    return vertices, faces


def sweep(rows, closed):
    vertices = [p for row in rows for p in row]
    faces = []
    n = len(rows[0])
    for i in range(len(rows) if closed else len(rows) - 1):
        a, b = n * i, n * ((i + 1) % len(rows))
        for j in range(n):
            k = (j + 1) % n
            faces.append((a + j, a + k, b + k, b + j))
    if not closed:
        faces.extend([tuple(range(n)), tuple(range(len(vertices) - n, len(vertices)))])
    return vertices, faces
