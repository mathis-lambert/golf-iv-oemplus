"""Small surface tools. Section stations are in millimetres in the body frame."""

from math import cos, sin, tau, copysign
from mathutils import Vector
from wheels import geometry


def surface(name, rows, material, *, wrap=False, ring=False, cap=False, sharp=0.78):
    """Stitch adjacent sections. 'wrap' closes each row, 'ring' closes the path."""
    width, length = len(rows[0]), len(rows)
    points = [Vector(p) * 0.001 for row in rows for p in row]
    faces = []
    for i in range(length if ring else length - 1):
        a, b = i * width, (i + 1) % length * width
        for j in range(width if wrap else width - 1):
            k = (j + 1) % width
            faces.append((a + j, a + k, b + k, b + j))
    if cap:
        faces.extend([tuple(range(width)), tuple(range(len(points) - width, len(points)))])
    obj = geometry(name, points, faces, material)
    if sharp:
        obj.data.set_sharp_from_angle(angle=sharp)
    if cap:
        for i in [-2, -1]:
            obj.data.polygons[i].use_smooth = False
    return obj


def oval(n=36, power=0.56):
    def power_signed(x):
        return copysign(abs(x) ** power, x)

    return [(power_signed(cos(i * tau / n)), power_signed(sin(i * tau / n))) for i in range(n)]


def path(points, count=4, loop=True):
    """Centripetal Catmull–Rom. Varying spans retain short corner radii."""
    p = [Vector(v) for v in points]
    p = [p[-1] if loop else p[0] * 2 - p[1]] + p + (p[:2] if loop else [p[-1] * 2 - p[-2]])
    result = []
    for a, b, c, d in zip(p, p[1:], p[2:], p[3:]):
        h, j, k = [(q - r).length ** 0.5 for q, r in ((a, b), (b, c), (c, d))]
        m = ((b - a) * (j / h) + (c - b) * (h / j)) * (j / (h + j))
        n = ((c - b) * (k / j) + (d - c) * (j / k)) * (j / (j + k))
        for index in range(count):
            t = index / count
            result.append((b * (1 + 2 * t) + m * t) * (1 - t) ** 2 + (c * (3 - 2 * t) - n * (1 - t)) * t * t)
    if not loop:
        result.append(p[-2])
    return result


def outline(loop):
    """Local outward normal for a counterclockwise path in two dimensions."""
    for i, p in enumerate(loop):
        v = (loop[(i + 1) % len(loop)] - loop[i - 1]).normalized()
        yield p, Vector((v.y, -v.x))
