"""Small mesh operations for rotating parts. Section drawings in millimetres."""

from math import sin, cos, tau, pi, radians
from wheels import geometry


def polar(r, angle, x):
    return x, r * sin(angle), r * cos(angle)


class Mesh:
    def __init__(self):
        self.vertices = []
        self.faces = []
        self.seams = {}

    def ring(self, points, weld=False):
        result = []
        for point in points:
            key = tuple(round(v, 5) for v in point) if weld else None
            if weld and key in self.seams:
                result.append(self.seams[key])
                continue
            result.append(len(self.vertices))
            if weld:
                self.seams[key] = result[-1]
            self.vertices.append(tuple(v * 0.001 for v in point))
        return result

    def bridge(self, first, second, closed=True):
        assert len(first) == len(second)
        for i in range(0 if closed else 1, len(first)):
            self.faces.append((first[i - 1], first[i], second[i], second[i - 1]))

    def loft(self, loops, caps=False):
        for i in range(1, len(loops)):
            self.bridge(loops[i - 1], loops[i])
        if caps:
            self.faces.extend((loops[0], loops[-1]))
        else:
            self.bridge(loops[0], loops[-1])

    def turn(self, profile, segments=80, center=(0, 0), phase=0, caps=False):
        """Revolve a profile of (radius, axial depth) around local X."""
        angles = [phase + i * tau / segments for i in range(segments)]
        loops = [
            self.ring((x, center[0] + r * sin(a), center[1] + r * cos(a)) for a in angles) for r, x in profile
        ]
        self.loft(loops, caps)

    def object(self, name, mat, sharp=50):
        obj = geometry("WheelPart_" + name, self.vertices, self.faces, mat)
        if sharp:
            obj.data.set_sharp_from_angle(angle=radians(sharp))
        return obj


def stud_sectors(inner, outer):
    """Five shared sectors oriented around their through-bores, 100 mm pitch circle."""
    for i in range(5):
        a = i * tau / 5
        sector = []
        for r, direction in ((inner, 1), (outer, -1)):
            for j in range(-4, 5):
                sector.append((r, a + direction * j * tau / 40))
            for dr in (0.25, 0.5, 0.75):
                sector.append((r + direction * dr * (outer - inner), a + direction * tau / 10))
        angles = [a - (j + 8) * pi / 12 for j in range(24)]
        yield sector, 50 * sin(a), 50 * cos(a), angles


def pierced_plate(name, mat, inner, outer, rear, front, hole=7.6):
    """Annulus with five through-bores on a 100 mm pitch circle."""
    mesh = Mesh()
    for sector, cy, cz, angles in stud_sectors(inner, outer):
        faces = []
        holes = []
        for x in (rear, front):
            border = mesh.ring((polar(r, b, x) for r, b in sector), weld=True)
            bore = mesh.ring((x, cy + hole * sin(t), cz + hole * cos(t)) for t in angles)
            mesh.bridge(border, bore)
            faces.append(border)
            holes.append(bore)
        mesh.bridge(*holes)
        for j in (0, 12):
            mesh.bridge(faces[0][j : j + 9], faces[1][j : j + 9], closed=False)
    return mesh.object(name, mat)


def tube(mesh, path, segments=10):
    """Loft varying sections normal to a polyline. Each sample is (X,Y,Z,radius)."""
    from mathutils import Vector

    points = [Vector(p[:3]) for p in path]
    loops = []
    up = Vector((0, 1, 0))
    for j, (center, sample) in enumerate(zip(points, path)):
        axis = (points[min(j + 1, len(path) - 1)] - points[max(0, j - 1)]).normalized()
        if abs(axis.dot(up)) > 0.995:
            up = axis.orthogonal()
        east = axis.cross(up).normalized()
        up = east.cross(axis).normalized()
        loops.append(
            mesh.ring(
                center + sample[3] * (cos(i * tau / segments) * east + sin(i * tau / segments) * up)
                for i in range(segments)
            )
        )
    mesh.loft(loops, caps=True)
