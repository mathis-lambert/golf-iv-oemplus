"""The two factory steering wheels of the Golf 1J, three-spoke sport and four-spoke.

blender -b --factory-startup --python Art/steering_wheels.py

Millimetres in the plane of the rim: x to the driver's right, y up, z towards the driver.
Silhouettes were read off the photographs listed in refs-volant.md. No image is reused.
"""

import math
import os
import tempfile

import bpy
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

HERE = os.path.dirname(os.path.abspath(__file__))
OUTPUT = os.path.join(HERE, "..", "Sources", "GolfApp", "Resources", "SteeringWheel.usdz")
WORK = tempfile.mkdtemp(prefix="wheel-")
# Hub and tilt of the wheel already fitted in Golf.usdz.
FRAME = Matrix(((-1, 0, 0, 0.32), (0, -0.36, 0.933, -0.1935), (0, 0.933, 0.36, 0.816), (0, 0, 0, 1)))
TILE = 64.0  # side of the grain textures, mm


# ---------------------------------------------------------------- distance field


def smin(a, b, k):
    h = np.clip(0.5 + 0.5 * (b - a) / k, 0, 1)
    return b * (1 - h) + a * h - k * h * (1 - h)


def smax(a, b, k):
    return -smin(-a, -b, k)


def ramp(x, a, b):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def oval(u, v, a, b, n):
    """Superellipse distance, close to exact near the skin."""
    k = (np.abs(u / a) ** n + np.abs(v / b) ** n + 1e-12) ** (1 / n)
    return (k - 1) * np.minimum(a, b)


def beam(p, start, end, half, thick, z0, z1, n=2.8):
    """Spoke between two points of the plane, constant section, free ends inside other volumes."""
    s, e = np.array(start, float), np.array(end, float)
    length = np.linalg.norm(e - s)
    d = (e - s) / length
    q = p[..., :2] - s
    along = q @ d
    across = q @ np.array([-d[1], d[0]])
    t = np.clip(along / length, 0, 1)
    body = oval(across, p[..., 2] - (z0 + (z1 - z0) * t), half, thick, n)
    return smax(body, np.maximum(-along, along - length), 3)


class Rim:
    def __init__(self, diameter, radial, axial, swell):
        self.a, self.b, self.r, self.swell = radial, axial, diameter / 2 - radial, swell

    def section(self, angle):
        """Half widths. Thumb rests above the side spokes, 25 degrees up."""
        near = np.exp(-(((np.abs(np.arcsin(np.clip(np.sin(angle), -1, 1))) - 0.42) / 0.2) ** 2)) * (np.sin(angle) > 0)
        return self.a + self.swell * near, self.b + self.swell * 0.6 * near

    def __call__(self, p):
        rho = np.hypot(p[..., 0], p[..., 1])
        a, b = self.section(np.arctan2(p[..., 1], p[..., 0]))
        return oval(rho - (self.r + self.a - a), p[..., 2], a, b, 2.15)


def gradient(field, p, h=0.25):
    g = np.stack([field(p + np.eye(3)[i] * h) - field(p - np.eye(3)[i] * h) for i in range(3)], -1) / (2 * h)
    return g


def project(field, p, steps=5):
    for _ in range(steps):
        g = gradient(field, p)
        p = p - (field(p) / np.maximum((g * g).sum(-1), 0.05))[..., None] * g
    return p


def skin(field, size, low, high):
    """Surface nets. Returns points and quads."""
    axes = [np.arange(low[i], high[i] + size, size) for i in range(3)]
    p = np.stack(np.meshgrid(*axes, indexing="ij"), -1)
    v = field(p)
    inside = v < 0
    shape = np.array(v.shape) - 1
    total = np.zeros((*shape, 3))
    count = np.zeros(shape)
    corners = [(i, j, k) for i in (0, 1) for j in (0, 1) for k in (0, 1)]

    def part(a, c):
        return a[c[0] : c[0] + shape[0], c[1] : c[1] + shape[1], c[2] : c[2] + shape[2]]

    for c in corners:
        for axis in range(3):
            if c[axis]:
                continue
            d = list(c)
            d[axis] = 1
            va, vb = part(v, c), part(v, d)
            cut = (va < 0) != (vb < 0)
            t = np.where(cut, va / np.where(cut, va - vb, 1), 0)[..., None]
            total += np.where(cut[..., None], part(p, c) * (1 - t) + part(p, d) * t, 0)
            count += cut
    live = count > 0
    index = -np.ones(shape, int)
    index[live] = np.arange(live.sum())
    points = total[live] / count[live][:, None]
    quads = []
    for axis in range(3):
        o1, o2 = (axis + 1) % 3, (axis + 2) % 3
        s0 = [slice(1, -1)] * 3
        s0[axis] = slice(0, -1)
        s1 = list(s0)
        s1[axis] = slice(1, None)
        a, b = inside[tuple(s0)], inside[tuple(s1)]
        base = np.argwhere(a != b)
        out = a[a != b]
        base[:, o1] += 1
        base[:, o2] += 1
        ring = []
        for u, w in ((0, 0), (1, 0), (1, 1), (0, 1)):
            q = base.copy()
            q[:, o1] -= u
            q[:, o2] -= w
            ring.append(index[tuple(q.T)])
        ring = np.stack(ring, -1)
        ring[~out] = ring[~out][:, ::-1]
        quads.append(ring)
    return points, np.concatenate(quads)


# ---------------------------------------------------------------- meshes


class Part:
    """One mesh per material."""

    def __init__(self):
        self.points, self.normals, self.faces, self.uvs = [], [], [], []
        self.tint, self.solid = [], []
        self.count = 0

    def add(self, points, faces, normals=None, uv=None, sharp=0.9, tint=None):
        """uv: per-vertex mm coordinates, box projection when omitted.
        tint: shade of artwork laid on another skin, which then casts no occlusion."""
        points = np.asarray(points, float)
        faces = [tuple(int(i) for i in f) for f in faces]
        if normals is None:
            points, faces, normals, origin = smooth(points, faces, sharp)
            if uv is not None:
                uv = np.asarray(uv)[origin]
            if tint is not None:
                tint = np.broadcast_to(tint, (origin.max() + 1,))[origin]
        self.tint.append(np.full(len(points), np.nan) if tint is None else np.broadcast_to(tint, (len(points),)))
        self.solid += [tint is None] * len(faces)
        for f in faces:
            if uv is None:
                c = points[list(f)]
                n = np.abs(np.cross(c[1] - c[0], c[2] - c[0]))
                axis = int(np.argmax(n * (1, 1, 1.4)))
                keep = [(1, 2), (0, 2), (0, 1)][axis]
                self.uvs.append([(q[keep[0]] / TILE, q[keep[1]] / TILE) for q in c])
            else:
                self.uvs.append([(uv[i][0] / TILE, uv[i][1] / TILE) for i in f])
            self.faces.append(tuple(i + self.count for i in f))
        self.points.append(points)
        self.normals.append(np.asarray(normals))
        self.count += len(points)


def smooth(points, faces, angle):
    """Split the edges sharper than the angle, then weight the normals by area."""
    mesh = bpy.data.meshes.new("s")
    mesh.from_pydata(points.tolist(), [], faces)
    mesh.validate()
    mesh.shade_smooth()
    mesh.set_sharp_from_angle(angle=angle)
    corner = np.array([n.vector for n in mesh.corner_normals])
    table, out_p, out_n, out_f, origin = {}, [], [], [], []
    for poly in mesh.polygons:
        f = []
        for li in poly.loop_indices:
            vi = mesh.loops[li].vertex_index
            key = (vi, *np.round(corner[li], 2))
            if key not in table:
                table[key] = len(out_p)
                out_p.append(points[vi])
                out_n.append(corner[li])
                origin.append(vi)
            f.append(table[key])
        out_f.append(tuple(f))
    bpy.data.meshes.remove(mesh)
    return np.array(out_p), out_f, np.array(out_n), np.array(origin)


def decimate(points, quads, target):
    mesh = bpy.data.meshes.new("d")
    mesh.from_pydata(points.tolist(), [], quads.tolist())
    obj = bpy.data.objects.new("d", mesh)
    bpy.context.collection.objects.link(obj)
    mod = obj.modifiers.new("d", "DECIMATE")
    mod.ratio = min(1, target / (2 * len(quads)))
    done = obj.evaluated_get(bpy.context.evaluated_depsgraph_get()).to_mesh()
    p = np.array([v.co for v in done.vertices])
    f = [tuple(q.vertices) for q in done.polygons]
    obj.to_mesh_clear()
    bpy.data.objects.remove(obj)
    return p, f


def leather(part, field, rim, target, cell=2.0, hidden=None, plain=()):
    """plain: arcs of bare rim in degrees, meshed as an even grid so that the outline stays round."""
    outer = rim.r + rim.a + 4
    p, quads = skin(field, cell, (-outer, -outer, -60), (outer, outer, 30))
    p = project(field, p)
    if hidden is not None:
        quads = quads[~hidden(p[quads].mean(1))]
    angle = np.degrees(np.arctan2(p[:, 1], p[:, 0])) % 360
    around = np.abs(np.arctan2(p[:, 2], np.hypot(p[:, 0], p[:, 1]) - rim.r))
    edge = 1.45
    quads = quads[~(around[quads] < edge - 0.06).all(1)]
    for lo, hi, first, last, count in [(-180, 180, -edge, edge, 15)] + [(lo, hi, edge, 2 * np.pi - edge, 17) for lo, hi in plain]:
        if first > 0:
            quads = quads[~((angle[quads] > lo + 1) & (angle[quads] < hi - 1)).all(1)]
        a, b = np.radians(np.linspace(lo, hi, int((hi - lo) / 1.8) + 1)), np.linspace(first, last, count)
        rows = [seam_point(rim, field, np.full(len(b), t), b) for t in a]
        q, f = grid(rows, closed=False)
        n = gradient(field, q)
        n /= np.linalg.norm(n, axis=1)[:, None]
        turn = np.tile(b, len(a))
        real = np.arctan2(q[:, 2], np.hypot(q[:, 0], q[:, 1]) - rim.r)
        real = turn + (real - turn + np.pi) % (2 * np.pi) - np.pi
        part.add(q, f, normals=n, uv=np.column_stack([np.repeat(a, len(b)) * rim.r, real * 16]))
    p, faces = decimate(p, quads, target)
    p = project(field, p, 3)
    n = gradient(field, p)
    n /= np.linalg.norm(n, axis=1)[:, None]
    # The unrolled rim keeps an even grain; the spokes are projected from their dominant side.
    centres = np.array([p[list(f)].mean(0) for f in faces])
    normal = np.array([n[list(f)].mean(0) for f in faces])
    ring = np.abs(rim(centres)) < 0.5
    for f, c, m, on in zip(faces, centres, normal, ring):
        q = p[list(f)]
        if on:
            a0 = math.atan2(c[1], c[0])
            b0 = math.atan2(c[2], np.hypot(c[0], c[1]) - rim.r)
            a = np.arctan2(q[:, 1], q[:, 0])
            b = np.arctan2(q[:, 2], np.hypot(q[:, 0], q[:, 1]) - rim.r)
            a = a0 + (a - a0 + np.pi) % (2 * np.pi) - np.pi
            b = b0 + (b - b0 + np.pi) % (2 * np.pi) - np.pi
            uv = np.stack([a * rim.r, b * 16], -1)
        else:
            axis = int(np.argmax(np.abs(m) * (1, 1, 1.4)))
            uv = q[:, [(1, 2), (0, 2), (0, 1)][axis]]
        part.uvs.append([tuple(t / TILE) for t in uv])
        part.faces.append(tuple(int(i) + part.count for i in f))
    part.tint.append(np.full(len(p), np.nan))
    part.solid += [True] * len(faces)
    part.points.append(p)
    part.normals.append(n)
    part.count += len(p)


def face_along(points, faces, direction):
    """Flip an open strip that looks away from the given direction."""
    q = points[list(faces[len(faces) // 2])]
    if np.dot(np.cross(q[1] - q[0], q[2] - q[0]), direction[faces[len(faces) // 2][0]]) < 0:
        print("strip flipped")
        return [f[::-1] for f in faces]
    return faces


def grid(rows, closed=True):
    """Quads between successive rows of equal length."""
    m = len(rows[0])
    faces = []
    for r in range(len(rows) - 1):
        for i in range(m if closed else m - 1):
            j = (i + 1) % m
            faces.append((r * m + i, r * m + j, (r + 1) * m + j, (r + 1) * m + i))
    return np.concatenate(rows), faces


# ---------------------------------------------------------------- cushion


def spline(points, corners=(), step=3.1):
    """Closed Catmull-Rom outline through the right half, mirrored, resampled evenly."""
    right = [np.array(p, float) for p in points]
    hard = [tuple(p) for p in corners]
    left = [q * (-1, 1) for q in reversed(right) if abs(q[0]) > 1e-6]
    loop = right + left
    n = len(loop)
    is_hard = [(abs(q[0]), q[1]) in hard for q in loop]
    out = []
    for i in range(n):
        p0, p1, p2, p3 = (loop[(i + k) % n] for k in (-1, 0, 1, 2))
        if is_hard[i]:
            p0 = 2 * p1 - p2
        if is_hard[(i + 1) % n]:
            p3 = 2 * p2 - p1
        for t in np.linspace(0, 1, 24, endpoint=False):
            out.append(0.5 * (2 * p1 + (p2 - p0) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t**2 + (3 * p1 - p0 - 3 * p2 + p3) * t**3))
    out = np.array(out)
    seg = np.linalg.norm(np.roll(out, -1, 0) - out, axis=1)
    s = np.concatenate([[0], np.cumsum(seg)])
    m = int(s[-1] / step)
    want = np.linspace(0, s[-1], m, endpoint=False)
    closed = np.vstack([out, out[:1]])
    return np.stack([np.interp(want, s, closed[:, k]) for k in (0, 1)], -1)


def distance(p, a, b):
    """Distance from points to a set of segments."""
    d = b - a
    t = np.clip(((p[:, None] - a) * d).sum(-1) / np.maximum((d * d).sum(-1), 1e-9), 0, 1)
    return np.linalg.norm(p[:, None] - a - t[..., None] * d, axis=-1).min(1)


def roll(d, width, drop):
    x = np.clip(1 - d / width, 0, 1)
    return drop * (1 - np.sqrt(np.maximum(1 - x * x, 0)))


class Cushion:
    def __init__(self, outline, centre, crown, free, width, drop, seat, groove=None, skirt=-20):
        self.o, self.c, self.crown = outline, np.array(centre, float), crown
        self.width, self.drop, self.seat, self.groove, self.skirt = width, drop, seat, groove, skirt
        nxt = np.roll(outline, -1, 0)
        keep = free((outline + nxt) / 2)
        self.free = outline[keep], nxt[keep]
        self.every = outline, nxt

    def height(self, p):
        p = np.asarray(p, float)
        z = self.crown(p) - roll(distance(p, *self.free), self.width, self.drop) - roll(distance(p, *self.every), 1.6, 1.4)
        if self.groove:
            r = np.linalg.norm(p - self.c, axis=1)
            z = z - 1.7 * np.exp(-(np.abs((r - self.groove) / 0.75) ** 3)) + 0.7 * ramp(-r, -self.groove, -self.groove + 3)
        return z

    def build(self, part):
        o = self.o
        ray = o - self.c
        reach = np.linalg.norm(ray, axis=1)[:, None]
        ray = ray / reach
        # Even columns on the circle; the outline itself runs almost radially near the corners.
        turn = np.unwrap(np.arctan2(ray[:, 1], ray[:, 0]))
        even = turn[0] + np.sign(turn[-1] - turn[0]) * 2 * np.pi * np.arange(len(o)) / len(o)
        turn = np.maximum.accumulate((turn * 0.7 + even * 0.3) * np.sign(turn[-1] - turn[0])) * np.sign(turn[-1] - turn[0])
        ray = np.column_stack([np.cos(turn), np.sin(turn)])
        rows = [self.c + ray * r for r in ((self.seat, self.seat + 1) if not self.groove else (self.seat, self.seat + 1, (self.seat + self.groove) / 2))]
        start = self.seat + 1
        if self.groove:
            rows += [self.c + ray * (self.groove + d) for d in (-3, -1.7, -1.1, -0.7, -0.35, 0, 0.35, 0.7, 1.1, 1.7, 3)]
            start = self.groove + 3
        for t in (0.14, 0.3, 0.46, 0.6, 0.72, 0.81, 0.88, 0.925, 0.955, 0.975, 0.988, 0.996, 1):
            rows.append((self.c + ray * start) * (1 - t) + o * t)
        out = (o - self.c) / reach
        solid = [np.column_stack([r, self.height(r)]) for r in rows]
        edge = solid[-1]
        for inset, z in ((0.0, 0.35), (0.6, 0.8), (3, 1.0)):
            q = edge.copy()
            q[:, :2] -= out * inset
            q[:, 2] = edge[:, 2] * (1 - z) + self.skirt * z
            solid.append(q)
        p, f = grid(solid)
        part.add(p, [q[::-1] for q in f] if np.cross(o[0] - self.c, o[1] - self.c) < 0 else f, uv=p[:, :2], sharp=1.2)

    def lay(self, pts, lift):
        """Place flat artwork on the crowned face."""
        pts = np.asarray(pts, float)
        return np.column_stack([pts, self.height(pts) + lift])


# ---------------------------------------------------------------- small parts


def offset(poly, d):
    """Move a counter-clockwise polygon inwards with mitred corners."""
    poly = np.asarray(poly, float)
    e = np.roll(poly, -1, 0) - poly
    e /= np.linalg.norm(e, axis=1)[:, None]
    n = np.column_stack([-e[:, 1], e[:, 0]])
    before = np.roll(n, 1, 0)
    m = before + n
    m /= np.maximum((m * m).sum(1) / 2, 0.35)[:, None]
    return poly + m * d


def prism(part, poly, place, base, top, bevel, tint=None):
    """Raised bevelled shape, place(points, height) puts it on a surface."""
    from mathutils.geometry import tessellate_polygon

    poly = np.asarray(poly, float)
    nxt = np.roll(poly, -1, 0)
    if (poly[:, 0] * nxt[:, 1] - nxt[:, 0] * poly[:, 1]).sum() < 0:
        poly = poly[::-1]
    rows = [place(poly, base), place(poly, top - bevel), place(offset(poly, bevel * 0.35), top - bevel * 0.3), place(offset(poly, bevel), top)]
    p, f = grid(rows)
    cap = len(p) - len(poly)
    for a, b, c in tessellate_polygon([[Vector((*q, 0)) for q in offset(poly, bevel)]]):
        t = (a, b, c)
        q = poly[list(t)]
        if np.cross(q[1] - q[0], q[2] - q[0]) < 0:
            t = (a, c, b)
        f.append(tuple(cap + i for i in t))
    part.add(p, f, sharp=0.35, tint=tint)


def lathe(part, profile, centre, z, count=128, sharp=0.6, tint=None):
    a = np.linspace(0, 2 * np.pi, count, endpoint=False)
    rows = [np.column_stack([centre[0] + r * np.cos(a), centre[1] + r * np.sin(a), np.full(count, z + h)]) for r, h in profile]
    p, f = grid(rows)
    part.add(p, [q[::-1] for q in f], sharp=sharp, tint=tint)


# Monogram in units of the clear radius inside the ring, 100 = inner edge.
V = [(-55, 88), (-34, 98), (0, 21.5), (34, 98), (55, 88), (12.4, 3), (-12.4, 3)]
W = [(-95, 36), (-82, 64), (-40, -53), (-13, -3), (13, -3), (40, -53), (82, 64), (95, 36), (50.5, -89), (31, -99), (0, -31), (-31, -99), (-50.5, -89)]


def badge(chrome, dark, centre, z, radius):
    """Chrome bezel, black ground, chrome ring and separate letters."""
    s = radius
    crown = 0.0021  # the disc is slightly domed, which is what shades the letters

    def domed(profile):
        return [(r, h - crown * r * r) for r, h in profile]

    lathe(dark, domed([(s * 0.9, 0), (s * 0.75, 0), (s * 0.6, 0), (s * 0.4, 0), (s * 0.2, 0), (0.01, 0)]), centre, z - 0.5, 96, tint=1)
    lathe(chrome, [(s + 0.5, -2.2), (s, -0.5), (s * 0.985, 0.35), (s * 0.95, 0.85), (s * 0.9, 0.95), (s * 0.865, 0.6), (s * 0.85, 0), (s * 0.848, -1)], centre, z)
    ring = 0.655
    lathe(chrome, domed([(s * 0.77, -1), (s * 0.768, 0.25), (s * 0.758, 0.45), (s * (ring + 0.01), 0.45), (s * ring, 0.3), (s * ring, -1)]), centre, z, sharp=0.35)
    k = s * ring / 100

    def place(q, h):
        return np.column_stack([q * k + centre, z + h - crown * k * k * (q * q).sum(1)])

    def fit(poly):
        """The ends of the strokes run under the ring."""
        out = []
        for i, q in enumerate(poly):
            q = np.array(q, float)
            out.append(q * (100.6 / np.linalg.norm(q)) if np.linalg.norm(q) > 90 else q)
        return out

    for letter in (V, W):
        prism(chrome, fit(letter), place, -1, 0.42, 0.22)


def text(string, size):
    curve = bpy.data.curves.new("t", "FONT")
    curve.body, curve.size, curve.space_character = string, size, 1.35
    curve.align_x, curve.align_y = "CENTER", "CENTER"
    curve.resolution_u = 3
    for path in ("/System/Library/Fonts/Supplemental/Arial Bold.ttf", "/System/Library/Fonts/Helvetica.ttc"):
        if os.path.exists(path):
            curve.font = bpy.data.fonts.load(path)
            break
    curve.extrude = 0.14
    curve.bevel_depth = 0.06
    curve.bevel_resolution = 0
    obj = bpy.data.objects.new("t", curve)
    bpy.context.collection.objects.link(obj)
    mesh = obj.evaluated_get(bpy.context.evaluated_depsgraph_get()).to_mesh()
    p = np.array([v.co for v in mesh.vertices])
    p[:, 0] *= 1.18
    f = [tuple(q.vertices) for q in mesh.polygons]
    obj.to_mesh_clear()
    bpy.data.objects.remove(obj)
    return p, f


def legend(cushion, pad, y, w, h):
    """AIRBAG in a shallow oval, as moulded in the cover."""
    n = 72
    a = np.linspace(0, 2 * np.pi, n, endpoint=False)

    def loop(dx):
        # Rounded slot rather than an ellipse.
        c, s = np.cos(a), np.sin(a)
        return np.column_stack([(w / 2 + dx) * np.sign(c) * np.abs(c) ** 0.8, y + (h / 2 + dx) * np.sign(s) * np.abs(s) ** 0.95])

    rows = [cushion.lay(loop(d), u) for d, u in ((1.3, -0.1), (0.9, 0.22), (0.35, 0.32), (-0.1, 0.2), (-0.35, 0.03))]
    p, f = grid(rows)
    pad.add(p, [q[::-1] for q in f], uv=p[:, :2], tint=1)
    rows = [cushion.lay((loop(-0.3) - (0, y)) * k + (0, y), 0.05) for k in (1, 0.6, 0.2, 0.01)]
    p, f = grid(rows)
    pad.add(p, [q[::-1] for q in f], uv=p[:, :2] * 0.02, tint=0.5)
    p, f = text("AIRBAG", h * 0.52)
    base = cushion.lay(p[:, :2] + (0, y), 0)
    base[:, 2] += p[:, 2] + 0.2
    pad.add(base, f, sharp=0.4, tint=1.9)


def horn(cushion, pad, x, y, s):
    """Moulded horn pictogram."""

    def place(q, h):
        return cushion.lay(np.asarray(q) * s + (x, y), h)

    prism(pad, [(-3.6, -0.75), (-1.0, -0.7), (0.4, -0.95), (1.4, -1.6), (2.0, -2.5), (2.0, 2.5), (1.4, 1.6), (0.4, 0.95), (-1.0, 0.7), (-3.6, 0.75)], place, -0.1, 0.5, 0.12, 1.15)
    for r in (3.5, 4.8):
        for lo, hi in ((-0.55, 0.55),):
            t = np.linspace(lo, hi, 5)
            q = [(r * math.cos(k), r * math.sin(k)) for k in t] + [((r - 0.5) * math.cos(k), (r - 0.5) * math.sin(k)) for k in t[::-1]]
            prism(pad, q, place, -0.1, 0.45, 0.1, 1.15)


def seam_point(rim, field, angle, b):
    """Skin of the wheel seen from the centre of the rim section."""
    a, d = rim.section(angle)
    c, s = np.cos(b), np.sin(b)
    k = (np.abs(c / a) ** 2.15 + np.abs(s / d) ** 2.15) ** (-1 / 2.15)
    rho = rim.r + rim.a - a + k * c
    return project(field, np.stack([rho * np.cos(angle), rho * np.sin(angle), k * s * np.ones_like(rho)], -1), 3)


def stitch(rim, field, arcs, b0, hide, thread, pitch=5.4):
    """Two leather edges folded into a groove and laced with crossed thread."""
    for lo, hi in arcs:
        n = int(round((hi - lo) * (rim.r - rim.a) / pitch))
        fine = np.linspace(lo, hi, int(n * 1.2) + 1)
        fade = ramp(np.minimum(np.arange(len(fine)), np.arange(len(fine))[::-1]), -1, 5)
        rows, uv = [], []
        for t, h in ((-4.6, -0.5), (-3.6, 0.12), (-2.5, 0.42), (-1.5, 0.4), (-0.75, 0.0), (0, -0.75), (0.75, 0.0), (1.5, 0.4), (2.5, 0.42), (3.6, 0.12), (4.6, -0.5)):
            p = seam_point(rim, field, fine, b0 + t / rim.a)
            g = gradient(field, p)
            g /= np.linalg.norm(g, axis=1)[:, None]
            rows.append(p + g * (h * fade)[:, None])
            uv.append(np.column_stack([fine * rim.r, np.full(len(fine), (b0 + t / rim.a) * 16)]))
        p, f = grid(rows, closed=False)
        f = face_along(p, f, gradient(field, p))
        hide.add(p, f, uv=np.concatenate(uv), tint=np.repeat([1, 1, 1, 0.85, 0.5, 0.25, 0.5, 0.85, 1, 1, 1], len(fine)))
        ang = lambda k: lo + (hi - lo) * np.asarray(k, float) / n
        for i in range(1, n - 1):
            for side in (-1, 1):
                t = np.linspace(-1, 1, 5)
                where = ang(i + 0.5 + t * 0.47)
                path = seam_point(rim, field, where, b0 + side * t * 2.35 / rim.a)
                g = gradient(field, path)
                g /= np.linalg.norm(g, axis=1)[:, None]
                lift = np.array([-0.35, 0.46, 0.52, 0.46, -0.35]) + (0.28 * (1 - t * t) if side > 0 else 0)
                path = path + g * (lift + 0.12)[:, None]
                tube(thread, path, g, 0.47)


def tube(part, path, up, radius, sides=4):
    d = np.gradient(path, axis=0)
    d /= np.linalg.norm(d, axis=1)[:, None]
    side = np.cross(d, up)
    rows = []
    a = np.linspace(0, 2 * np.pi, sides, endpoint=False)
    for i, r in enumerate(radius * np.array([0.75] + [1] * (len(path) - 2) + [0.75])):
        rows.append(path[i] + r * (np.cos(a)[:, None] * side[i] + np.sin(a)[:, None] * np.cross(side[i], d[i])))
    p, f = grid(rows)
    c = np.repeat(path, sides, 0)
    n = p - c
    n /= np.linalg.norm(n, axis=1)[:, None]
    # Outward faces whatever the direction of the lacing.
    q = p[list(f[0])]
    if np.dot(np.cross(q[1] - q[0], q[2] - q[0]), n[f[0][0]]) < 0:
        f = [t[::-1] for t in f]
    part.add(p, f, normals=n, uv=np.column_stack([np.repeat(np.arange(len(path)), sides) * 1.1, np.tile(np.arange(sides), len(path)) * 0.6]), tint=1)


def join(rim, field, angle, hide, slant=0.0):
    """Butt joint between two leather panels, all around the section."""
    b = np.linspace(-np.pi, np.pi, 36, endpoint=False)
    rows, uv = [], []
    for t, h in ((-3.4, -0.4), (-2.2, 0.12), (-1.0, 0.36), (-0.42, 0.2), (0, -0.25), (0.42, 0.2), (1.0, 0.36), (2.2, 0.12), (3.4, -0.4)):
        p = seam_point(rim, field, np.full(len(b), angle + t / rim.r) + slant * np.sin(b), b)
        g = gradient(field, p)
        g /= np.linalg.norm(g, axis=1)[:, None]
        rows.append(p + g * h)
        uv.append(np.column_stack([np.full(len(b), angle * rim.r + t), b * 16]))
    p, f = grid(rows)
    f = face_along(p, f, gradient(field, p))
    hide.add(p, f, uv=np.concatenate(uv), tint=np.repeat([1, 1, 0.95, 0.5, 0.2, 0.5, 0.95, 1, 1], len(b)))


def back(outline, dark, top, seat, depth, radius):
    """Closed hub cover down to the column shroud."""
    n = len(outline)
    a = np.arctan2(outline[:, 1], outline[:, 0])
    ring = np.column_stack([np.cos(a), np.sin(a)]) * radius
    rows = []
    for t, z in ((0, top), (0.02, seat), (0.12, seat - 5), (0.6, seat - 14), (1, seat - 20), (1, depth)):
        rows.append(np.column_stack([outline * (1 - t) + ring * t, np.full(n, z)]))
    p, f = grid(rows)
    if np.cross(outline[0], outline[1]) > 0:
        f = [q[::-1] for q in f]
    dark.add(p, f, sharp=0.7)


def plan(outline, step=1.0):
    """Signed distance to the outline in the plane, tabulated once, negative inside."""
    a, b = outline, np.roll(outline, -1, 0)
    axis = np.arange(-210, 211, step)
    gx, gy = np.meshgrid(axis, axis, indexing="ij")
    grid_points = np.column_stack([gx.ravel(), gy.ravel()])
    out = np.full(len(grid_points), 60.0)
    near = np.hypot(*grid_points.T) < 170
    q = grid_points[near]
    d = np.concatenate([distance(c, a, b) for c in np.array_split(q, 12)])
    hit = np.zeros(len(q), bool)
    for i in range(len(a)):
        cross = (a[i, 1] > q[:, 1]) != (b[i, 1] > q[:, 1])
        hit ^= cross & (q[:, 0] < (b[i, 0] - a[i, 0]) * (q[:, 1] - a[i, 1]) / (b[i, 1] - a[i, 1] + 1e-12) + a[i, 0])
    out[near] = np.where(hit, -d, d)
    table = out.reshape(gx.shape)

    def flat(p):
        u = np.clip((p[..., 0] + 210) / step, 0, len(axis) - 1.001)
        v = np.clip((p[..., 1] + 210) / step, 0, len(axis) - 1.001)
        i, j = u.astype(int), v.astype(int)
        u, v = u - i, v - j
        return (table[i, j] * (1 - u) + table[i + 1, j] * u) * (1 - v) + (table[i, j + 1] * (1 - u) + table[i + 1, j + 1] * u) * v

    return flat


# ---------------------------------------------------------------- the two wheels


def three_spoke():
    rim = Rim(372, 14.6, 16.6, 1.5)
    ends = [(131, 30.6), (141, -13.2), (30.6, -125.6)]
    outline = spline(
        [(0, 73), (20, 72.3), (40, 68.5), (55, 62.5), (69, 54.5), (90, 43), (111, 34.8), ends[0], (139, 19), (142.2, 4), ends[1],
         (127, -14.2), (112, -17.6), (100, -24), (90, -34.5), (80, -49), (69, -64), (55, -79.5), (43, -91), (35, -102), (31.4, -113), ends[2], (0, -126)],
        ends,
    )
    flat = plan(outline)

    def field(p):
        d = rim(p)
        q = np.concatenate([np.abs(p[..., :1]), p[..., 1:]], -1)
        side = beam(q, (118, 8), (164, 8.5), 21.8, 10.5, -1.5, 0.5, 3.2)
        foot = beam(p, (0, -118), (0, -163), 31.5, 10, -4, 0, 3.2)
        d = smin(smin(d, side, 15), foot, 17)
        return smax(d, 0.5 - flat(p), 2.5)

    parts = {k: Part() for k in ("Leather", "Pad", "Black", "Thread", "Chrome")}
    leather(parts["Leather"], field, rim, 14400, plain=((38, 142), (200, 238), (302, 340)))
    cushion = Cushion(
        outline, (0, 10.5),
        crown=lambda p: 15.5 - 6.5 * np.abs(p[:, 0] / 141) ** 1.6 - np.where(p[:, 1] < 0, 9.5 * np.abs(p[:, 1] / 126) ** 1.5, 2.5 * (p[:, 1] / 73) ** 2),
        free=lambda m: (np.abs(m[:, 0]) < 130.5) & (m[:, 1] > -125) | (m[:, 1] < -13.5) & (m[:, 1] > -125),
        width=15, drop=11, seat=34.2, groove=52.5,
    )
    cushion.build(parts["Pad"])
    z = float(cushion.height(np.array([[34.2, 10.5]]))[0])
    badge(parts["Chrome"], parts["Black"], cushion.c, z, 34)
    legend(cushion, parts["Pad"], -99, 40, 10.5)
    for x in (-112, 112):
        horn(cushion, parts["Pad"], x, 12, 1.15)
    lace = [(math.radians(18), math.radians(162)), (math.radians(188.5), math.radians(244.3)), (math.radians(295.7), math.radians(351.5))]
    stitch(rim, field, lace, math.radians(155), parts["Leather"], parts["Thread"])
    for a in (-90 - 25, -90 + 25):
        join(rim, field, math.radians(a), parts["Leather"], 0.02 if a < -90 else -0.02)
    back(outline * 1.004, parts["Black"], -4, -16, -62, 60)
    return parts


def four_spoke():
    rim = Rim(380, 15.6, 16.8, 1.2)
    shape = [(0, 53), (38, 52.2), (70, 49), (94, 43.5), (107, 36), (112.5, 25), (112.5, 11), (107.5, -1), (100, -12), (96, -28), (95.5, -44), (98, -58),
             (99.5, -69), (95, -80), (84, -88), (66, -92), (38, -94), (0, -94.6)]
    outline = spline([(x * 1.03, y * 1.03) for x, y in shape])
    flat = plan(outline)

    def field(p):
        d = rim(p)
        q = np.concatenate([np.abs(p[..., :1]), p[..., 1:]], -1)
        side = beam(q, (92, 12.5), (166, 14), 16.2, 10.5, -4, 0, 2.6)
        low = beam(q, (66, -55), (121, -106), 18.5, 10.5, -5, -1, 2.6)
        hub = smax(flat(p) + 0.5, np.abs(p[..., 2] + 13) - 13, 5)
        spokes = smin(smin(side, low, 6), hub, 9)
        return smin(d, spokes, 21)

    parts = {k: Part() for k in ("Foam", "Pad", "Black", "Chrome")}
    leather(parts["Foam"], field, rim, 30000, plain=((38, 142), (246, 294)), hidden=lambda q: flat(q) < -7)
    cushion = Cushion(
        outline, (0, 5.5),
        crown=lambda p: 19 - 4.5 * (p[:, 0] / 112) ** 2 - 4 * (np.abs(p[:, 1] + 20) / 74) ** 2.2,
        free=lambda m: np.ones(len(m), bool), width=17, drop=12, seat=30.6, skirt=-6,
    )
    cushion.build(parts["Pad"])
    z = float(cushion.height(np.array([[30.6, 5.5]]))[0])
    badge(parts["Chrome"], parts["Black"], cushion.c, z, 30.4)
    legend(cushion, parts["Pad"], -48, 55, 12)
    horn(cushion, parts["Pad"], 0, -72, 1.25)
    back(outline * 0.93, parts["Black"], -14, -24, -62, 60)
    return parts


# ---------------------------------------------------------------- grain textures


def cells(size, count, jitter, seed, warp=0.0, stretch=1.0):
    """Tileable cellular height, 0 in the furrows and 1 on the pebbles."""
    rng = np.random.default_rng(seed)
    y, x = np.mgrid[0:size, 0:size] / size
    if warp:
        for f in (3, 5, 9):
            p = rng.random(4) * 2 * np.pi
            x, y = x + warp / f * np.sin(2 * np.pi * f * y + p[0]) * np.cos(2 * np.pi * (f - 1) * x + p[1]), y + warp / f * np.sin(2 * np.pi * f * x + p[2]) * np.cos(2 * np.pi * (f - 2) * y + p[3])
    ny = int(count * stretch)
    shift = rng.random((ny, count, 2)) * jitter + (1 - jitter) / 2
    u, v = x * count, y * ny
    i, j = np.floor(u).astype(int), np.floor(v).astype(int)
    f1, f2 = np.full(x.shape, 9.0), np.full(x.shape, 9.0)
    for dj in (-1, 0, 1):
        for di in (-1, 0, 1):
            s = shift[(j + dj) % ny, (i + di) % count]
            d = np.hypot(i + di + s[..., 0] - u, j + dj + s[..., 1] - v)
            f2 = np.where(d < f1, f1, np.minimum(f2, d))
            f1 = np.minimum(f1, d)
    return ramp(f2 - f1, 0.0, 0.42) * (1 - 0.35 * f1)


def noise(size, seed, low, high):
    rng = np.random.default_rng(seed)
    f = np.fft.fft2(rng.standard_normal((size, size)))
    k = np.hypot(*np.meshgrid(np.fft.fftfreq(size) * size, np.fft.fftfreq(size) * size))
    out = np.real(np.fft.ifft2(f * np.exp(-((k / high) ** 2)) * (k > low)))
    return out / np.abs(out).max()


def save(name, rgb, color):
    h, w = rgb.shape[:2]
    image = bpy.data.images.new(name, w, h, alpha=False)
    image.colorspace_settings.name = "sRGB" if color else "Non-Color"
    flat = np.ones((h, w, 4), "f")
    flat[..., :3] = rgb
    image.pixels.foreach_set(flat.ravel())
    image.filepath_raw = os.path.join(WORK, name + ".png")
    image.file_format = "PNG"
    image.save()
    return image


def surface(name, height, relief, color, rough, furrow):
    """relief in mm. Returns the material fed by its three maps."""
    size = height.shape[0]
    px = TILE / size
    dx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) * relief / (2 * px)
    dy = (np.roll(height, -1, 0) - np.roll(height, 1, 0)) * relief / (2 * px)
    n = np.stack([-dx, -dy, np.ones_like(dx)], -1)
    n /= np.linalg.norm(n, axis=-1)[..., None]
    wide = noise(size, 5, 0, 5)
    normal = save(name + "Normal", np.round((n * 0.5 + 0.5) * 127.5) / 127.5, False)
    r = rough + furrow * (1 - height) + 0.035 * wide
    roughness = save(name + "Rough", np.repeat(r[::2, ::2, None], 3, 2), False)
    tint = np.array(color) * (0.8 + 0.22 * height + 0.05 * wide)[..., None]
    base = save(name + "Color", tint[::2, ::2], True)

    mat = bpy.data.materials.new("Wheel" + name)
    mat.use_nodes = True
    tree = mat.node_tree
    shader = next(k for k in tree.nodes if k.type == "BSDF_PRINCIPLED")

    def image(img):
        node = tree.nodes.new("ShaderNodeTexImage")
        node.image = img
        return node.outputs["Color"]

    tree.links.new(image(base), shader.inputs["Base Color"])
    tree.links.new(image(roughness), shader.inputs["Roughness"])
    bump = tree.nodes.new("ShaderNodeNormalMap")
    tree.links.new(image(normal), bump.inputs["Color"])
    tree.links.new(bump.outputs["Normal"], shader.inputs["Normal"])
    return mat


def plain(name, color, rough, metal=0.0):
    mat = bpy.data.materials.new("Wheel" + name)
    mat.use_nodes = True
    shader = next(k for k in mat.node_tree.nodes if k.type == "BSDF_PRINCIPLED")
    shader.inputs["Base Color"].default_value = (*color, 1)
    shader.inputs["Roughness"].default_value = rough
    shader.inputs["Metallic"].default_value = metal
    return mat


def materials():
    nappa = cells(1024, 50, 0.95, 3, 0.02) * 0.8 + 0.1 * noise(1024, 8, 20, 90) + 0.1
    pebble = cells(1024, 42, 1.0, 4, 0.05, 1.3) * 0.85 + 0.12 * noise(1024, 9, 20, 110) + 0.05
    foam = cells(1024, 32, 1.0, 6, 0.09, 1.5) * 0.85 + 0.12 * noise(1024, 7, 20, 110) + 0.05
    return {
        "Leather": surface("Leather", nappa, 0.075, (0.112, 0.115, 0.121), 0.35, 0.18),
        "Foam": surface("Foam", foam, 0.11, (0.128, 0.132, 0.140), 0.56, 0.16),
        "Pad": surface("Pad", pebble, 0.10, (0.121, 0.125, 0.133), 0.62, 0.14),
        "Black": plain("Black", (0.006, 0.006, 0.007), 0.42),
        "Thread": plain("Thread", (0.085, 0.087, 0.093), 0.7),
        "Chrome": plain("Chrome", (0.60, 0.61, 0.63), 0.27, 0.95),
    }


# ---------------------------------------------------------------- assembly


def occlusion(parts, rays=24, reach=34.0):
    """Sky visibility of each vertex, kept in the second UV channel."""
    points, faces, base = [], [], 0
    for part in parts.values():
        points += np.concatenate(part.points).tolist()
        faces += [tuple(i + base for i in f) for f, solid in zip(part.faces, part.solid) if solid]
        base += part.count
    tree = BVHTree.FromPolygons(points, faces)
    k = np.arange(rays) + 0.5
    r, a = np.sqrt(k / rays), k * 2.399963
    dirs = np.column_stack([r * np.cos(a), r * np.sin(a), np.sqrt(1 - r * r)])
    out = {}
    for name, part in parts.items():
        p, n = np.concatenate(part.points), np.concatenate(part.normals)
        side = np.cross(n, np.where(np.abs(n[:, :1]) > 0.8, [[0, 1.0, 0]], [[1.0, 0, 0]]))
        side /= np.linalg.norm(side, axis=1)[:, None]
        other = np.cross(n, side)
        value = np.zeros(len(p))
        tint = np.concatenate(part.tint)
        lift = np.where(np.isnan(tint), 0.12, 1.2)
        for i in range(len(p)):
            world = dirs[:, :1] * side[i] + dirs[:, 1:2] * other[i] + dirs[:, 2:] * n[i]
            start = Vector(p[i] + n[i] * lift[i])
            shade = 0.0
            for d in world:
                hit = tree.ray_cast(start, Vector(d), reach)[3]
                if hit is not None:
                    shade += (1 - hit / reach) ** 0.7
            value[i] = 1 - shade / rays
        out[name] = value * np.nan_to_num(tint, nan=1.0)
    return out


def outward(part):
    """Wind every face the way its normals look."""
    p, n = np.concatenate(part.points), np.concatenate(part.normals)
    for i, f in enumerate(part.faces):
        q = p[list(f)]
        if np.dot(np.cross(q[1] - q[0], q[2] - q[0]), n[list(f)].sum(0)) < 0:
            part.faces[i], part.uvs[i] = f[::-1], part.uvs[i][::-1]


def emit(prefix, parts, mats):
    shade = occlusion(parts)
    triangles = 0
    for name, part in parts.items():
        outward(part)
        mesh = bpy.data.meshes.new(f"{prefix}_{name}_Mesh")
        points = np.concatenate(part.points)
        mesh.from_pydata((points / 1000).tolist(), [], part.faces)
        uv = mesh.uv_layers.new(name="UVMap")
        uv.data.foreach_set("uv", np.array([c for f in part.uvs for c in f], "f").ravel())
        ao = mesh.uv_layers.new(name="Shade")
        loops = np.array([i for f in part.faces for i in f])
        ao.data.foreach_set("uv", np.column_stack([np.clip(shade[name][loops] / 2, 0, 1), np.full(len(loops), 0.5)]).astype("f").ravel())
        mesh.uv_layers.active = uv
        uv.active_render = True
        mesh.shade_smooth()
        mesh.normals_split_custom_set_from_vertices(np.concatenate(part.normals).tolist())
        mesh.materials.append(mats[name])
        obj = bpy.data.objects.new(f"{prefix}_{name}", mesh)
        obj.matrix_world = FRAME
        bpy.context.collection.objects.link(obj)
        size = sum(len(f) - 2 for f in part.faces)
        triangles += size
        print(f"{obj.name}: {size} triangles")
    print(prefix, triangles, "triangles")
    assert triangles <= 60000


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    wheels = {"Cabin_Wheel3": three_spoke(), "Cabin_Wheel4": four_spoke()}
    mats = materials()
    for prefix, parts in wheels.items():
        emit(prefix, parts, mats)
    bpy.ops.wm.usd_export(filepath=os.path.abspath(OUTPUT), export_materials=True, export_textures_mode="NEW", evaluation_mode="RENDER")
    print("Size", round(os.path.getsize(OUTPUT) / 1e6, 2), "MB")


main()
