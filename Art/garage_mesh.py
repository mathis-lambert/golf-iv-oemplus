"""Meshes of the workshop. Coordinates are those of the app: metres, y up, nose of the car towards +z."""

import math
import bpy
from mathutils import Matrix, Vector


class Part:
    """Faces of one object, in app coordinates."""

    def __init__(self, name):
        self.name, self.v, self.f, self.m, self.s, self.uv = name, [], [], [], [], {}

    def add(self, verts, faces, mat, smooth=False):
        n = len(self.v)
        self.v += [tuple(p) for p in verts]
        self.f += [tuple(n + i for i in f) for f in faces]
        self.m += [mat] * len(faces)
        self.s += [smooth] * len(faces)

    def move(self, start, to=(0, 0, 0), turn=0.0, axis=None, angle=0.0, scale=1.0):
        """Everything added since `start = len(p.v)`: leans around `axis`, turns around y, then moves."""
        r = Matrix.Rotation(math.radians(turn), 3, "Y")
        if axis:
            r = r @ Matrix.Rotation(math.radians(angle), 3, Vector(axis))
        for i in range(start, len(self.v)):
            self.v[i] = tuple(r @ (Vector(self.v[i]) * scale) + Vector(to))

    def box(self, c, d, mat, bevel=0.006, turn=0.0, tilt=0.0):
        """Chamfered box. turn around y, tilt around z, in degrees."""
        h = [k / 2 for k in d]
        b = min(bevel, *[k * 0.45 for k in h])
        verts, index = [], {}
        for sx in (-1, 1):
            for sy in (-1, 1):
                for sz in (-1, 1):
                    s = (sx, sy, sz)
                    for axis in range(3):
                        index[s, axis] = len(verts)
                        verts.append([s[k] * (h[k] - (0 if k == axis else b)) for k in range(3)])
        faces = []
        corners = lambda axis, side: [
            tuple(side if k == axis else (p if k == (axis + 1) % 3 else q) for k in range(3))
            for p, q in [(-1, -1), (1, -1), (1, 1), (-1, 1)]
        ]
        for axis in range(3):
            for side in (-1, 1):
                f = [index[c, axis] for c in corners(axis, side)]
                faces.append(f if side > 0 else f[::-1])
        for axis in range(3):
            i, j = (axis + 1) % 3, (axis + 2) % 3
            for a in (-1, 1):
                for e in (-1, 1):
                    lo, hi = [0] * 3, [0] * 3
                    lo[i] = hi[i] = a
                    lo[j] = hi[j] = e
                    lo[axis], hi[axis] = -1, 1
                    lo, hi = tuple(lo), tuple(hi)
                    f = [index[lo, i], index[hi, i], index[hi, j], index[lo, j]]
                    faces.append(f if a * e < 0 else f[::-1])
        for s in {k[0] for k in index}:
            f = [index[s, 0], index[s, 1], index[s, 2]]
            faces.append(f if s[0] * s[1] * s[2] > 0 else f[::-1])
        ct, st, cz, sz_ = math.cos(math.radians(turn)), math.sin(math.radians(turn)), math.cos(math.radians(tilt)), math.sin(math.radians(tilt))
        out = []
        for x, y, z in verts:
            x, y = x * cz - y * sz_, x * sz_ + y * cz
            x, z = x * ct + z * st, -x * st + z * ct
            out.append((x + c[0], y + c[1], z + c[2]))
        self.add(out, faces, mat)

    def lathe(self, c, axis, profile, mat, n=32, smooth=True, caps=True):
        """profile: (radius, height along axis) from bottom to top. Without caps, the light goes through."""
        axis = Vector(axis).normalized()
        u = axis.orthogonal().normalized()
        w = axis.cross(u)
        verts, faces = [], []
        for r, h in profile:
            for i in range(n):
                t = 2 * math.pi * i / n
                verts.append(Vector(c) + axis * h + (u * math.cos(t) + w * math.sin(t)) * r)
        for k in range(len(profile) - 1):
            for i in range(n):
                j = (i + 1) % n
                faces.append((k * n + i, k * n + j, (k + 1) * n + j, (k + 1) * n + i))
        if caps and profile[0][0] > 1e-4:
            faces.append(tuple(range(n))[::-1])
        if caps and profile[-1][0] > 1e-4:
            faces.append(tuple(range((len(profile) - 1) * n, len(profile) * n)))
        self.add(verts, faces, mat, smooth)

    def rod(self, a, b, r, mat, n=12, bevel=0.0):
        a, b = Vector(a), Vector(b)
        h = (b - a).length
        p = [(r, 0), (r, h)] if not bevel else [(r - bevel, 0), (r, bevel), (r, h - bevel), (r - bevel, h)]
        self.lathe(a, b - a, p, mat, n)

    def ring(self, c, axis, R, r, mat, n=28, m=10, a0=0.0, a1=360.0, up=None):
        """Torus or part of it."""
        axis = Vector(axis).normalized()
        u = Vector(up).normalized() if up else axis.orthogonal().normalized()
        w = axis.cross(u)
        full = a1 - a0 >= 360
        verts, faces = [], []
        steps = n if full else n + 1
        for i in range(steps):
            t = math.radians(a0 + (a1 - a0) * i / n)
            d = u * math.cos(t) + w * math.sin(t)
            for k in range(m):
                s = 2 * math.pi * k / m
                verts.append(Vector(c) + d * (R + r * math.cos(s)) + axis * r * math.sin(s))
        for i in range(n):
            j = (i + 1) % steps
            for k in range(m):
                q = (k + 1) % m
                faces.append((i * m + k, j * m + k, j * m + q, i * m + q))
        self.add(verts, faces, mat, True)

    def plate(self, outline, origin, u, v, depth, mat):
        """Extruded polygon: outline in the (u, v) plane, counter clockwise seen from u x v."""
        o, u, v = Vector(origin), Vector(u), Vector(v)
        n = u.cross(v).normalized() * depth
        k = len(outline)
        low = [o + u * a + v * b for a, b in outline]
        faces = [tuple(range(k, 2 * k))]
        if depth > 0.004:
            faces += [(i, (i + 1) % k, k + (i + 1) % k, k + i) for i in range(k)]
        self.add(low + [p + n for p in low], faces, mat)

    def quad(self, a, b, c, d, mat):
        self.add([a, b, c, d], [(0, 1, 2, 3)], mat)

    def picture(self, c, w, h, place):
        """Printed rectangle facing +z. place: x, y, width, height on the sheet, in pixels from the top left."""
        x, y, z = c
        a, b = w / 2, h / 2
        self.uv[len(self.f)] = place
        self.quad((x - a, y - b, z), (x + a, y - b, z), (x + a, y + b, z), (x - a, y + b, z), "Print")

    def dial(self, c, r, place, n=40):
        """Round print facing +z."""
        x, y, z = c
        circle = [(math.cos(k * math.tau / n), math.sin(k * math.tau / n)) for k in range(n)]
        self.uv[len(self.f)] = place
        self.add([(x + r * a, y + r * b, z) for a, b in circle], [tuple(range(n))], "Print")

    def tube(self, path, r, mat, m=8, close=False):
        """Hose, cable or bent pipe along a list of points."""
        pts = [Vector(q) for q in path]
        n = len(pts)
        verts, faces = [], []
        side = None
        for i, q in enumerate(pts):
            d = (pts[(i + 1) % n] - pts[i - 1]) if close else pts[min(i + 1, n - 1)] - pts[max(i - 1, 0)]
            d.normalize()
            side = d.orthogonal().normalized() if side is None else (side - d * side.dot(d)).normalized()
            up = d.cross(side)
            verts += [q + (side * math.cos(math.tau * k / m) + up * math.sin(math.tau * k / m)) * r for k in range(m)]
        for i in range(n if close else n - 1):
            j = (i + 1) % n
            faces += [(i * m + k, i * m + (k + 1) % m, j * m + (k + 1) % m, j * m + k) for k in range(m)]
        if not close:
            faces += [tuple(range(m))[::-1], tuple(range((n - 1) * m, n * m))]
        self.add(verts, faces, mat, True)

    def cull(self, box):
        """Drops the faces that no lens inside `box` can see: backs against a wall, undersides on the floor."""
        corners = [Vector((x, y, z)) for x in box[0] for y in box[1] for z in box[2]]
        keep = []
        for i, f in enumerate(self.f):
            a, b, c = (Vector(self.v[k]) for k in (f[0], f[1], f[2]))
            n = (b - a).cross(c - b)
            if len(f) > 3 and n.length < 1e-9:
                n = (Vector(self.v[f[2]]) - b).cross(Vector(self.v[f[3]]) - Vector(self.v[f[2]]))
            if n.length < 1e-12 or any(n.dot(q - a) > 0 for q in corners):
                keep.append(i)
        self.uv = {k: self.uv[i] for k, i in enumerate(keep) if i in self.uv}
        self.f, self.m, self.s = ([values[i] for i in keep] for values in (self.f, self.m, self.s))
        used = sorted({k for f in self.f for k in f})
        place = {k: i for i, k in enumerate(used)}
        self.v, self.f = [self.v[k] for k in used], [tuple(place[k] for k in f) for f in self.f]

    def build(self, mats, sheet=(4096, 3072)):
        mesh = bpy.data.meshes.new(self.name)
        mesh.from_pydata([(x, -z, y) for x, y, z in self.v], [], self.f)
        names = sorted(set(self.m))
        for n in names:
            mesh.materials.append(mats[n])
        mesh.polygons.foreach_set("material_index", [names.index(m) for m in self.m])
        mesh.polygons.foreach_set("use_smooth", self.s)
        layer = mesh.uv_layers.new(name="UVMap")
        for i, (x, y, w, h) in self.uv.items():
            loops = mesh.polygons[i].loop_indices
            turn = [k * math.tau / len(loops) for k in range(len(loops))]
            spots = ((0, 1), (1, 1), (1, 0), (0, 0)) if len(loops) == 4 else [(0.5 + math.cos(t) / 2, 0.5 - math.sin(t) / 2) for t in turn]
            for k, (a, b) in zip(loops, spots):
                layer.data[k].uv = ((x + a * w) / sheet[0], 1 - (y + b * h) / sheet[1])
        mesh.update()
        mesh.set_sharp_from_angle(angle=math.radians(38))
        o = bpy.data.objects.new(self.name, mesh)
        bpy.context.collection.objects.link(o)
        return o


def bend(points, radius, steps=5):
    """Path with rounded corners."""
    pts = [Vector(q) for q in points]
    out = [pts[0]]
    for a, b, c in zip(pts, pts[1:], pts[2:]):
        u, v = (a - b), (c - b)
        r = min(radius, u.length * 0.49, v.length * 0.49)
        p, q = b + u.normalized() * r, b + v.normalized() * r
        out += [p.lerp(b, t).lerp(b.lerp(q, t), t) for t in (k / steps for k in range(steps + 1))]
    return out + [pts[-1]]
