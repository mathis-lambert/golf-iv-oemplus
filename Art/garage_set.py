"""What stands in the workshop. Each wall is laid out on its elevation: u to the right, y up, z out of the wall."""

import json, math, os
import bpy
from mathutils import Matrix, Vector
from garage_mesh import Part, bend

W, L, H = 5.4, 7.0, 3.5  # half width, half length, height
WAIST = 1.12  # top of the painted dado
DOOR = (-1.55, 1.55, 0.0, 2.5)
WINDOWS = [(-4.75, -2.15, 1.32, 2.78), (2.15, 4.75, 1.32, 2.78)]

# places on the sheet drawn by garage_prints.swift
PRINTS = dict(plan=(0, 0, 2048, 1252), evening=(2048, 0, 900, 1272), order=(2960, 0, 900, 1272), motto=(0, 1280, 900, 1272), threads=(910, 1280, 900, 1272),
              plate0=(1820, 1280, 1000, 212), plate1=(1820, 1500, 1000, 212), plate2=(1820, 1720, 1000, 212), sign=(1820, 1950, 1200, 400),
              clock=(2832, 1282, 636, 636), gauge=(3484, 1284, 392, 392), radio=(3040, 1950, 800, 400))
LABELS = "M6 M8 ECROUS RONDELLES JOINTS FUSIBLES AMPOULES DURITES HUILE DOT4 GRAISSE ANTIGEL DEGRIPPANT FREINS PHARES DIVERS".split()
PRINTS |= {n: (k % 8 * 510, 2600 + k // 8 * 210, 500, 200) for k, n in enumerate(LABELS)}


# ---------------------------------------------------------------- parts borrowed from the car
def borrow():
    """Wheels and a seat of the car itself, made lighter. Returns {name: (verts, [(face, material)])}, centred, outside face or front to +z."""
    before = set(bpy.data.objects)
    bpy.ops.wm.usd_import(filepath=os.path.abspath("Art/Golf.usdz"))
    fresh = [o for o in bpy.data.objects if o not in before]
    found = {}
    def take(name, chosen, ratio, origin, turn, look):
        verts, faces = [], []
        for o in chosen:
            small = o.modifiers.new("Light", "DECIMATE")
            small.ratio = ratio(o)
            mesh = o.evaluated_get(bpy.context.evaluated_depsgraph_get()).to_mesh()
            n = len(verts)
            for v in mesh.vertices:
                q = o.matrix_world @ v.co
                verts.append(turn @ (Vector((q.x, q.z, -q.y)) - origin))
            faces += [([n + k for k in f.vertices], look(o)) for f in mesh.polygons]
        found[name] = (verts, faces)
    root = lambda o: o.parent.name if o.parent and o.parent.type != "EMPTY" or o.parent and o.parent.name.startswith(("WheelPart", "Cabin")) else o.name
    meshes = [o for o in fresh if o.type == "MESH"]
    def corner(o):
        q = o.matrix_world @ Vector(o.bound_box[0])
        return q.x > 0.4 and q.y < -0.8
    quarter = Matrix.Rotation(math.radians(-90), 3, "Y")
    for k, tail in enumerate(("", "_001", "_002", "_003")):
        names = {f"WheelPart_{n}{tail}": n for n in ("Casting", "Rim", "Hub", "Cap", "TyreAlt", "TyreAltShoulder")}
        chosen = [o for o in meshes if root(o) in names and corner(o)]
        kind = lambda o: names[root(o)]
        take(f"wheel{k}", chosen, lambda o: {"Casting": 0.34, "Rim": 0.16, "TyreAlt": 0.18, "TyreAltShoulder": 0.10}.get(kind(o), 0.4), Vector((0.755, 0.312, 1.2135)), quarter,
             lambda o: "Rubber" if kind(o).startswith("Tyre") else "Black" if kind(o) == "Cap" else "Rim")
    seat = [o for o in meshes if root(o).startswith("Cabin_SeatLeft") and not any(w in root(o) for w in ("Stitch", "Buckle", "Release", "Insert_", "Seam"))]
    cloth = lambda o: "Cloth" if any(w in root(o) for w in ("Cushion", "Insert")) else "Steel" if "Post" in root(o) else "Piping" if "Welt" in root(o) else "Seat"
    take("seat", seat, lambda o: 0.32, Vector((0.345, 0.28, -0.2)), Matrix.Identity(3), cloth)
    for o in fresh:
        bpy.data.objects.remove(o)
    return found


SPARES = {}


def spare(p, name, c, turn=0.0, lean=0.0, spin=0.0, paint=None):
    """A borrowed part. The wheels stand on their tread at y = 0, outside face to +z."""
    if not SPARES:
        SPARES.update(borrow())
    verts, faces = SPARES[name]
    roll = Matrix.Rotation(math.radians(spin), 3, "Z")
    start = len(p.v)
    for smooth_mat in sorted({m for _, m in faces}):
        chosen = [f for f, m in faces if m == smooth_mat]
        used = sorted({k for f in chosen for k in f})
        place = {k: i for i, k in enumerate(used)}
        p.add([roll @ verts[k] for k in used], [[place[k] for k in f] for f in chosen], paint if smooth_mat == "Rim" and paint else smooth_mat, True)
    if name.startswith("wheel"):
        for i in range(start, len(p.v)):
            p.v[i] = (p.v[i][0], p.v[i][1] + 0.312, p.v[i][2])
    p.move(start, c, turn, (1, 0, 0), lean)


# ---------------------------------------------------------------- furniture
def drawers(p, u0, u1, depth, y0, y1, rows, mat, face, back=0.03, opened=None):
    """Steel cabinet with its drawers. opened: (row, distance)."""
    w, mid = u1 - u0, (u0 + u1) / 2
    p.box((mid, (y0 + y1) / 2, (back + depth) / 2), (w, y1 - y0, depth - back), mat, 0.006)
    span, y = y1 - y0 - 0.04, y1 - 0.02
    for k, r in enumerate(rows):
        h = span * r / sum(rows)
        out = opened[1] if opened and opened[0] == k else 0.0
        z = depth + 0.010 + out
        p.box((mid, y - h / 2, z), (w - 0.03, h - 0.012, 0.022), face, 0.005)
        p.box((mid, y - 0.030, z + 0.022), (w * 0.62, 0.012, 0.026), "Steel", 0.003)
        if out:
            for s in (-1, 1):
                p.box((mid + s * (w / 2 - 0.035), y - h / 2 - 0.01, depth + out / 2), (0.012, h - 0.05, out), "Steel", 0.0)
            p.box((mid, y - h + 0.045, depth + out / 2), (w - 0.07, 0.006, out), "Foam", 0.0)
            for i in range(int((w - 0.12) / 0.055)):
                l = 0.26 - i * 0.012
                p.box((mid - w / 2 + 0.075 + i * 0.055, y - h + 0.055, depth + 0.02 + min(l, out - 0.03) / 2), (0.018, 0.01, min(l, out - 0.03)), "Chrome", 0.003)
        y -= h


def label(p, name, c, w, h=None):
    x, y, a, b = PRINTS[name]
    p.picture(c, w, h or w * b / a, (x, y, a, b))


def frame(p, name, u, y, w, mat="Black", edge=0.022):
    """Framed print, w wide."""
    _, _, a, b = PRINTS[name]
    h = w * b / a
    p.box((u, y, 0.012), (w + 2 * edge, h + 2 * edge, 0.024), mat, 0.004)
    label(p, name, (u, y, 0.0252), w)


def can(p, c, r, h, mat, name=None):
    p.lathe(c, (0, 1, 0), [(r * 0.97, 0), (r, 0.006), (r, h - 0.006), (r * 0.95, h), (r * 0.36, h + 0.004), (r * 0.32, h + 0.03), (0, h + 0.031)], mat, 20)
    if name:
        shell_label(p, name, c, r, h * 0.36, h * 0.40)


def shell_label(p, name, c, r, y, h, sweep=120):
    """Label wrapped around the front of a can."""
    x, top, a, b = PRINTS[name]
    n = 6
    for k in range(n):
        t0, t1 = (math.radians(-sweep / 2 + sweep * (k + i) / n) for i in (0, 1))
        q = [(c[0] + r * 1.012 * math.sin(t), c[1] + y + v, c[2] + r * 1.012 * math.cos(t)) for t, v in ((t0, 0), (t1, 0), (t1, h), (t0, h))]
        p.uv[len(p.f)] = (x + a * k / n, top, a / n, b)
        p.quad(*q, "Print")


def spray(p, c, mat, cap="Black"):
    p.lathe(c, (0, 1, 0), [(0.030, 0), (0.033, 0.004), (0.033, 0.165), (0.026, 0.182), (0.022, 0.184)], mat, 16)
    p.lathe((c[0], c[1] + 0.184, c[2]), (0, 1, 0), [(0.026, 0), (0.026, 0.035), (0.022, 0.040)], cap, 16)


def jar(p, c, fill, r=0.045, h=0.11):
    p.lathe(c, (0, 1, 0), [(r * 0.9, 0), (r, 0.008), (r, h * 0.62), (r, h * 0.63)], fill, 18)
    p.lathe((c[0], c[1] + h * 0.63, c[2]), (0, 1, 0), [(r, 0), (r, h * 0.2), (r * 0.8, h * 0.3)], "Glass", 18)
    p.lathe((c[0], c[1] + h * 0.92, c[2]), (0, 1, 0), [(r * 0.86, 0), (r * 0.86, 0.018), (r * 0.8, 0.021)], "Brass", 18)


def jerry(p, c, mat, turn=0.0):
    start = len(p.v)
    p.box((0, 0.21, 0), (0.33, 0.42, 0.15), mat, 0.035)
    for s in (-1, 1):  # pressed cross
        k = len(p.v)
        p.box((0, 0, 0), (0.36, 0.022, 0.008), mat, 0.003)
        p.move(k, (0, 0.2, 0.076), 0, (0, 0, 1), s * 46)
    for x in (-0.045, 0, 0.045):
        p.box((-0.03, 0.452, x), (0.18, 0.016, 0.014), mat, 0.005)
    p.box((-0.115, 0.435, 0), (0.016, 0.04, 0.11), mat, 0.004)
    p.box((0.055, 0.435, 0), (0.016, 0.04, 0.11), mat, 0.004)
    p.rod((0.115, 0.40, 0), (0.135, 0.455, 0), 0.028, "Steel", 14, 0.004)
    p.move(start, c, turn)


def crate(p, c, d, mat="Pine", turn=0.0):
    """Slatted wooden box."""
    w, h, t = d
    start = len(p.v)
    n = 3
    for s in (-1, 1):
        for k in range(n):
            p.box((0, h * (k + 0.5) / n, s * (t / 2 - 0.008)), (w, h / n - 0.012, 0.014), mat, 0.003)
            p.box((s * (w / 2 - 0.008), h * (k + 0.5) / n, 0), (0.014, h / n - 0.012, t - 0.03), mat, 0.003)
        for q in (-1, 1):
            p.box((s * (w / 2 - 0.03), h / 2, q * (t / 2 - 0.024)), (0.03, h, 0.02), mat, 0.003)
    p.box((0, 0.012, 0), (w - 0.03, 0.014, t - 0.03), mat, 0.0)
    p.move(start, c, turn)


def swan(p, u, y, reach=0.36):
    """Enamelled workshop lamp on a curved arm. Its bulb is in Tubes_Task."""
    p.lathe((u, y, 0), (0, 0, 1), [(0.05, 0), (0.05, 0.012), (0.02, 0.03)], "Iron", 18)
    p.tube(bend([(u, y, 0.02), (u, y, 0.09), (u, y + 0.20, 0.13), (u, y + 0.20, reach), (u, y + 0.10, reach)], 0.09), 0.011, "Iron", 8)
    p.lathe((u, y + 0.12, reach), (0, -1, 0), [(0.022, 0), (0.028, 0.03), (0.05, 0.06), (0.13, 0.13), (0.16, 0.165), (0.165, 0.17)], "Sage", 28, caps=False)
    p.lathe((u, y + 0.118, reach), (0, -1, 0), [(0.010, 0.05), (0.045, 0.066), (0.125, 0.136), (0.158, 0.168)][::-1], "White", 28, caps=False)


def bulb(p, u, y, reach=0.36, r=0.035):
    p.lathe((u, y + 0.03, reach), (0, -1, 0), [(0.012, -0.02), (r * 0.8, 0.0), (r, 0.025), (r * 0.75, 0.05), (0.0, 0.062)], "Task", 14)


def spanner(p, u, y, z, l):
    """Combination spanner hung by its ring, jaw down."""
    w = l * 0.042
    out = [(-w * 0.8, -l * 0.86), (-w * 2.1, -l * 0.92), (-w * 2.0, -l * 1.0), (-w * 0.95, -l * 1.035), (-w * 0.85, -l * 0.955), (w * 0.85, -l * 0.955),
           (w * 0.95, -l * 1.035), (w * 2.0, -l * 1.0), (w * 2.1, -l * 0.92), (w * 0.8, -l * 0.86), (w * 0.62, -w * 1.5), (-w * 0.62, -w * 1.5)]
    p.plate(out, (u, y, z), (1, 0, 0), (0, 1, 0), 0.007, "Chrome")
    p.ring((u, y, z + 0.005), (0, 0, 1), w * 1.35, w * 0.55, "Chrome", 14, 6)


def plier(p, u, y, z, l, mat):
    for s in (-1, 1):
        p.plate([(s * 0.004, 0), (s * 0.004, l * 0.33), (s * 0.018, l * 0.12), (s * 0.02, 0)][::-s], (u, y, z), (1, 0, 0), (0, 1, 0), 0.010, "Steel")
        p.tube([(u + s * 0.012, y + 0.012, z + 0.006), (u + s * 0.030, y - l * 0.20, z + 0.006), (u + s * 0.022, y - l * 0.62, z + 0.006)], 0.0085, mat, 8)
    p.lathe((u, y + 0.005, z), (0, 0, 1), [(0.016, 0), (0.016, 0.014), (0.012, 0.016)], "Steel", 14)


def driver(p, u, y, z, l, mat):
    p.lathe((u, y, z), (0, 1, 0), [(0.010, 0), (0.017, 0.012), (0.018, 0.05), (0.014, 0.085), (0.017, 0.10), (0.016, 0.112), (0.006, 0.115)], mat, 12)
    p.rod((u, y - l, z), (u, y, z), 0.0042, "Chrome", 8)


def hammer(p, u, y, z, l, head):
    p.lathe((u, y - l, z), (0, 1, 0), [(0.013, 0), (0.017, 0.02), (0.015, l * 0.4), (0.011, l * 0.75), (0.013, l)], "Oak", 12)
    p.lathe((u - 0.065, y, z), (1, 0, 0), [(0.012, 0), (0.021, 0.006), (0.021, 0.03), (0.015, 0.04), (0.017, 0.055), (0.017, 0.075), (0.013, 0.085), (0.020, 0.10), (0.020, 0.125), (0.012, 0.13)], head, 16)


def board(p, u0, u1, y0, y1):
    """Tool board: everything in its place, by size."""
    p.box(((u0 + u1) / 2, (y0 + y1) / 2, 0.016), (u1 - u0, y1 - y0, 0.024), "Board", 0.004)
    for y in (y0 - 0.012, y1 + 0.012):
        p.box(((u0 + u1) / 2, y, 0.02), (u1 - u0 + 0.05, 0.026, 0.038), "Oak", 0.004)
    for u in (u0 - 0.012, u1 + 0.012):
        p.box((u, (y0 + y1) / 2, 0.02), (0.026, y1 - y0, 0.038), "Oak", 0.004)
    z = 0.034
    top = y1 - 0.085
    # combination spanners, a rail of sockets below
    for i in range(13):
        l = 0.40 - i * 0.021
        spanner(p, u0 + 0.10 + i * 0.066 - i * i * 0.0011, top, z, l)
        p.rod((u0 + 0.10 + i * 0.066 - i * i * 0.0011, top + 0.004, 0.02), (u0 + 0.10 + i * 0.066 - i * i * 0.0011, top + 0.004, z + 0.02), 0.004, "Steel", 6)
    p.box((u0 + 0.42, y0 + 0.17, z), (0.66, 0.018, 0.012), "Steel", 0.003)
    for i in range(14):
        r = 0.019 - i * 0.0008
        p.lathe((u0 + 0.115 + i * 0.047, y0 + 0.17, z + 0.006), (0, 0, 1), [(r, 0), (r, 0.035), (r * 0.72, 0.036), (r * 0.70, 0.02)], "Chrome", 14)
    # ratchets and torque wrench, lying across
    for k, (l, y) in enumerate(((0.27, y0 + 0.305), (0.21, y0 + 0.255))):
        q = u0 + 0.12
        p.rod((q, y, z + 0.012), (q + l, y, z + 0.012), 0.0075, "Chrome", 10)
        p.rod((q + l * 0.62, y, z + 0.012), (q + l, y, z + 0.012), 0.013, "Black", 12, 0.004)
        p.lathe((q, y, z), (0, 0, 1), [(0.022, 0), (0.024, 0.004), (0.024, 0.02), (0.018, 0.026)], "Chrome", 18)
    p.rod((u0 + 0.44, y0 + 0.285, z + 0.014), (u0 + 0.86, y0 + 0.285, z + 0.014), 0.011, "Chrome", 12)
    p.rod((u0 + 0.72, y0 + 0.285, z + 0.014), (u0 + 0.88, y0 + 0.285, z + 0.014), 0.016, "Red", 12, 0.004)
    p.lathe((u0 + 0.44, y0 + 0.285, z), (0, 0, 1), [(0.026, 0), (0.026, 0.026), (0.02, 0.03)], "Chrome", 18)
    # screwdrivers in their rack
    a = u0 + 1.02
    p.box((a + 0.23, y1 - 0.20, z + 0.028), (0.56, 0.022, 0.056), "Oak", 0.003)
    for i in range(9):
        driver(p, a + i * 0.058, y1 - 0.189, z + 0.03, 0.20 - (i % 5) * 0.022, "Red" if i < 5 else "Amber")
    # pliers
    for i, mat in enumerate(("Red", "Red", "Navy", "Black", "Red")):
        plier(p, a + 0.02 + i * 0.105, y0 + 0.34, z, 0.24 - (i % 3) * 0.02, mat)
        p.rod((a + 0.02 + i * 0.105, y0 + 0.355, 0.02), (a + 0.02 + i * 0.105, y0 + 0.355, z + 0.028), 0.004, "Steel", 6)
    # hammers, mallet
    a = u0 + 1.68
    for i, (l, head) in enumerate(((0.31, "Steel"), (0.33, "Iron"), (0.29, "Rubber"))):
        hammer(p, a + i * 0.17, y1 - 0.13, z + 0.03, l, head)
        for s in (-1, 1):
            p.rod((a + i * 0.17 + s * 0.022, y1 - 0.158, 0.02), (a + i * 0.17 + s * 0.022, y1 - 0.158, z + 0.055), 0.004, "Steel", 6)
    # adjustable spanner, snips, water pump pliers
    for i in range(3):
        q, l = a + i * 0.12, 0.27 - i * 0.04
        p.plate([(-0.012, 0), (0.012, 0), (0.010, l * 0.74), (0.034, l * 0.82), (0.030, l), (0.012, l * 0.96), (0.012, l * 0.86), (-0.008, l * 0.88), (-0.012, l), (-0.030, l * 0.95), (-0.024, l * 0.78)],
                (q, y0 + 0.07, z), (1, 0, 0), (0, 1, 0), 0.011, "Chrome" if i else "Iron")
    # hacksaw
    a = u0 + 2.32
    y = y1 - 0.13
    p.tube(bend([(a, y - 0.09, z + 0.012), (a, y, z + 0.012), (a + 0.36, y, z + 0.012), (a + 0.36, y - 0.09, z + 0.012)], 0.03, 3), 0.007, "Red", 8)
    p.box((a + 0.18, y - 0.09, z + 0.012), (0.36, 0.014, 0.0025), "Steel", 0.0)
    p.box((a + 0.41, y - 0.055, z + 0.012), (0.035, 0.11, 0.024), "Black", 0.008, 0, 14)
    # try square, steel rule, calliper
    p.box((a + 0.05, y - 0.27, z), (0.026, 0.13, 0.018), "Oak", 0.003)
    p.box((a + 0.14, y - 0.215, z), (0.20, 0.028, 0.003), "Steel", 0.0)
    p.box((a + 0.36, y - 0.36, z), (0.022, 0.40, 0.002), "Steel", 0.0)
    p.box((a + 0.23, y - 0.42, z + 0.003), (0.20, 0.016, 0.005), "Chrome", 0.001)
    p.plate([(0, 0.04), (0.006, -0.055), (0.018, -0.02), (0.022, 0.04)], (a + 0.13, y - 0.43, z), (1, 0, 0), (0, 1, 0), 0.008, "Chrome")
    p.plate([(0, 0.03), (0.004, -0.02), (0.016, -0.055), (0.05, -0.012), (0.05, 0.03)], (a + 0.165, y - 0.43, z), (1, 0, 0), (0, 1, 0), 0.010, "Chrome")
    # belts, cable, tape
    a = u0 + 2.86
    for i, (R, mat) in enumerate(((0.10, "Rubber"), (0.085, "Rubber"), (0.075, "Black"))):
        for k in range(1 + (i == 2) * 2):
            p.ring((a + 0.06 + i * 0.20, y1 - 0.15 - R * 0.25, z + 0.012 + k * 0.012), (0, 0, 1), R, 0.0065, mat, 26, 6)
        p.rod((a + 0.06 + i * 0.20, y1 - 0.15 + R * 0.70, 0.02), (a + 0.06 + i * 0.20, y1 - 0.15 + R * 0.70, z + 0.06), 0.005, "Steel", 6)
    for i, mat in enumerate(("Black", "Red", "Amber", "White", "Black")):
        p.lathe((a + 0.02 + i * 0.115, y0 + 0.36, z), (0, 0, 1), [(0.026, 0), (0.046, 0), (0.046, 0.022), (0.026, 0.022), (0.026, 0)], mat, 20)
    # blow gun and grease gun
    p.rod((a + 0.02, y0 + 0.16, z + 0.02), (a + 0.24, y0 + 0.16, z + 0.02), 0.021, "Sage", 14, 0.006)
    p.rod((a + 0.24, y0 + 0.16, z + 0.02), (a + 0.40, y0 + 0.16, z + 0.02), 0.005, "Steel", 8)
    p.box((a + 0.10, y0 + 0.11, z + 0.02), (0.15, 0.010, 0.014), "Steel", 0.003, 0, 8)
    p.plate([(0, 0), (0.026, 0), (0.030, 0.10), (0.16, 0.115), (0.16, 0.135), (0, 0.14)], (a + 0.42, y0 + 0.06, z), (1, 0, 0), (0, 1, 0), 0.022, "Red")


def vice(p, c, mat="Sage"):
    x, y, z = c
    p.lathe((x, y, z), (0, 1, 0), [(0.085, 0), (0.085, 0.022), (0.06, 0.034), (0.055, 0.06)], mat, 24)
    p.box((x, y + 0.10, z - 0.03), (0.10, 0.09, 0.19), mat, 0.02)
    p.box((x, y + 0.155, z - 0.045), (0.15, 0.075, 0.075), mat, 0.014)
    p.box((x, y + 0.155, z + 0.065), (0.15, 0.075, 0.055), mat, 0.014)
    for q in (-0.004, 0.034):
        p.box((x, y + 0.182, z + q), (0.152, 0.030, 0.010), "Steel", 0.002)
    p.box((x, y + 0.195, z - 0.075), (0.07, 0.02, 0.06), "Steel", 0.006)
    p.box((x, y + 0.085, z + 0.08), (0.05, 0.05, 0.12), mat, 0.01)
    p.rod((x, y + 0.095, z + 0.12), (x, y + 0.095, z + 0.20), 0.014, "Chrome", 12)
    p.rod((x - 0.10, y + 0.075, z + 0.185), (x + 0.10, y + 0.115, z + 0.185), 0.006, "Chrome", 8)
    for s in (-1, 1):
        p.lathe((x + s * 0.10, y + 0.095 + s * 0.02, z + 0.185), (0, 0, 1), [(0, -0.011), (0.011, 0), (0, 0.011)], "Chrome", 8)


def head(p, c, turn=0.0):
    """Cylinder head of an eight valve four, upside down on the bench: chambers up."""
    start = len(p.v)
    p.box((0, 0.055, 0), (0.46, 0.09, 0.20), "Alu", 0.008)
    p.box((0, 0.101, 0), (0.47, 0.008, 0.21), "Chrome", 0.002)
    for i in range(4):
        x = -0.165 + i * 0.11
        p.lathe((x, 0.1055, 0), (0, 1, 0), [(0.0435, 0), (0.0435, 0.0012), (0.040, 0.0014), (0.032, 0.0005)], "Iron", 24)
        for z, r in ((-0.019, 0.019), (0.021, 0.015)):
            if i != 2:
                p.lathe((x, 0.1065, z), (0, 1, 0), [(r, 0), (r, 0.0014), (r * 0.8, 0.0018), (r * 0.76, 0.0008)], "Steel", 18)
            else:
                p.lathe((x, 0.107, z), (0, 1, 0), [(r, 0), (r, 0.0006)], "Black", 18)
        for z in (-0.085, 0.085):
            p.lathe((x + 0.055 if i < 3 else -0.215, 0.105, z), (0, 1, 0), [(0.007, 0), (0.007, 0.0012)], "Black", 10)
        p.lathe((x, 0.055, 0.10), (0, 0, 1), [(0.026, 0), (0.026, 0.016), (0.019, 0.016), (0.018, 0.002)], "Alu", 18)
    p.box((0, 0.055, 0.106), (0.44, 0.012, 0.010), "Alu", 0.002)
    p.move(start, c, turn)


def engine(p, c, turn=0.0):
    """Transverse four on its stand. Crank along x, belt side at -x."""
    start = len(p.v)
    p.box((0, 0.74, 0), (0.50, 0.30, 0.26), "Iron", 0.02)
    for i in range(4):  # cylinders showing through the casting
        p.lathe((-0.18 + i * 0.12, 0.62, 0.118), (0, 1, 0), [(0.045, 0), (0.05, 0.02), (0.05, 0.22), (0.045, 0.24)], "Iron", 14)
    for y in (0.64, 0.86):
        p.box((0, y, 0.0), (0.51, 0.022, 0.285), "Iron", 0.005)
    p.box((0, 0.56, 0.0), (0.46, 0.10, 0.24), "Black", 0.03)
    p.box((0.06, 0.49, 0.0), (0.28, 0.06, 0.20), "Black", 0.025)
    p.box((0, 0.945, 0), (0.50, 0.13, 0.22), "Alu", 0.012)
    p.box((0, 1.045, -0.01), (0.49, 0.075, 0.17), "Red", 0.022)
    for i in range(7):
        p.box((0, 1.084, -0.07 + i * 0.02), (0.40, 0.010, 0.009), "Red", 0.003)
    p.lathe((0.15, 1.08, -0.01), (0, 1, 0), [(0.03, 0), (0.034, 0.008), (0.034, 0.024), (0.026, 0.03)], "Black", 18)
    # four runners into a plenum
    for i in range(4):
        x = -0.18 + i * 0.12
        p.tube(bend([(x, 0.95, 0.10), (x, 0.95, 0.20), (x, 1.02, 0.27), (x, 1.12, 0.24)], 0.06), 0.022, "Alu", 10)
    p.rod((-0.24, 1.14, 0.235), (0.25, 1.14, 0.235), 0.045, "Alu", 18, 0.012)
    p.lathe((0.25, 1.14, 0.235), (1, 0, 0), [(0.036, 0), (0.036, 0.05), (0.028, 0.05), (0.027, 0.01)], "Black", 18)
    # exhaust and turbo at the back
    for i in range(4):
        x = -0.18 + i * 0.12
        p.tube(bend([(x, 0.93, -0.10), (x, 0.92, -0.17), (x * 0.4, 0.84, -0.19)], 0.05), 0.02, "Rust", 10)
    p.lathe((-0.05, 0.79, -0.21), (1, 0, 0), [(0.03, 0), (0.075, 0.012), (0.08, 0.045), (0.055, 0.07), (0.035, 0.08), (0.035, 0.12), (0.06, 0.135), (0.07, 0.16), (0.045, 0.185), (0.03, 0.20)], "Alu", 24)
    # belt side
    def pulley(y, z, r, mat="Steel"):
        p.lathe((-0.255, y, z), (-1, 0, 0), [(r * 0.96, 0), (r, 0.004), (r, 0.026), (r * 0.86, 0.030), (r * 0.80, 0.014), (r * 0.3, 0.014), (r * 0.26, 0.032)], mat, 26)
    pulley(0.63, 0.0, 0.075); pulley(0.80, 0.115, 0.05); pulley(0.96, 0.02, 0.085, "Iron"); pulley(0.72, 0.17, 0.035); pulley(0.80, 0.035, 0.028)
    p.tube([(-0.27, 0.63 - 0.077, 0.0), (-0.27, 0.60, 0.075), (-0.27, 0.71, 0.207), (-0.27, 0.82, 0.163), (-0.27, 0.845, 0.10), (-0.27, 0.70, -0.045), (-0.27, 0.60, -0.07)], 0.009, "Rubber", 6, True)
    p.rod((-0.23, 0.80, 0.115), (-0.08, 0.80, 0.145), 0.062, "Alu", 20, 0.012)
    p.lathe((0.10, 0.70, 0.13), (0, 0, 1), [(0.040, 0), (0.042, 0.01), (0.042, 0.09), (0.034, 0.10)], "White", 20)
    p.tube(bend([(-0.22, 1.10, 0.05), (-0.10, 1.12, 0.10), (0.10, 1.11, 0.09), (0.22, 1.02, 0.12), (0.26, 0.80, 0.10)], 0.06), 0.008, "Black", 6)
    # stand: tube frame on castors, head bolted to the gearbox side
    p.lathe((0.25, 0.78, 0), (1, 0, 0), [(0.11, 0), (0.11, 0.02), (0.04, 0.025), (0.04, 0.16)], "Steel", 24)
    p.box((0.42, 0.42, 0), (0.07, 0.84, 0.07), "Navy", 0.006)
    p.box((0.42, 0.10, 0), (0.07, 0.07, 0.72), "Navy", 0.006)
    p.box((-0.02, 0.10, 0), (0.86, 0.07, 0.07), "Navy", 0.006)
    p.box((-0.44, 0.10, 0), (0.07, 0.07, 0.40), "Navy", 0.006)
    p.box((0.28, 0.26, 0), (0.05, 0.42, 0.05), "Navy", 0.004, 0, 42)
    for x, z in ((0.42, 0.33), (0.42, -0.33), (-0.44, 0.17), (-0.44, -0.17)):
        p.rod((x, 0.035, z - 0.014), (x, 0.035, z + 0.014), 0.035, "Rubber", 16, 0.004)
        p.box((x, 0.06, z), (0.03, 0.03, 0.05), "Steel", 0.003)
    p.box((0, 0.012, 0.0), (0.42, 0.02, 0.30), "Steel", 0.006)  # drip tray
    p.move(start, c, turn)


def trolley(p, c, turn=0.0):
    """Red tool trolley, one drawer open, parts laid on top."""
    start = len(p.v)
    drawers(p, -0.36, 0.36, 0.22, 0.17, 0.90, [1, 1, 1, 1.2, 1.5, 2.2], "Red", "Red", back=-0.22, opened=(1, 0.24))
    p.box((0, 0.915, 0), (0.76, 0.03, 0.48), "Black", 0.008)
    for s in (-1, 1):
        p.box((s * 0.375, 0.94, 0), (0.012, 0.04, 0.48), "Black", 0.003)
    p.tube(bend([(-0.37, 0.80, -0.16), (-0.44, 0.80, -0.16), (-0.44, 0.80, 0.16), (-0.37, 0.80, 0.16)], 0.04), 0.012, "Chrome", 10)
    for x, z in ((-0.30, 0.16), (-0.30, -0.16), (0.30, 0.16), (0.30, -0.16)):
        p.rod((x - 0.018, 0.06, z), (x + 0.018, 0.06, z), 0.06, "Rubber", 20, 0.008)
        p.rod((x - 0.020, 0.06, z), (x + 0.020, 0.06, z), 0.03, "Steel", 14)
        p.box((x, 0.14, z), (0.07, 0.06, 0.07), "Iron", 0.006)
    # disc, pads and a cloth
    p.lathe((-0.17, 0.932, 0.02), (0, 1, 0), [(0.138, 0), (0.14, 0.003), (0.14, 0.018), (0.138, 0.021), (0.082, 0.021), (0.076, 0.048), (0.034, 0.048), (0.034, 0.01)], "Steel", 36)
    p.box((0.09, 0.945, -0.08), (0.13, 0.018, 0.055), "Iron", 0.006, 12)
    p.box((0.10, 0.945, 0.01), (0.13, 0.018, 0.055), "Iron", 0.006, 5)
    spray(p, (0.27, 0.932, -0.12), "Navy", "White")
    spray(p, (0.19, 0.932, -0.17), "Red")
    p.box((0.25, 0.937, 0.12), (0.17, 0.012, 0.13), "Rag", 0.005, 18)
    p.move(start, c, turn)


def jack(p, c, turn=0.0):
    """Low trolley jack, handle upright."""
    start = len(p.v)
    for s in (-1, 1):
        p.plate([(-0.34, 0.03), (0.36, 0.03), (0.36, 0.085), (0.05, 0.11), (-0.12, 0.165), (-0.30, 0.165), (-0.34, 0.12)], (0, 0, s * 0.10 + 0.005), (1, 0, 0), (0, 1, 0), 0.010, "Red")
        p.plate([(-0.34, 0.03), (0.36, 0.03), (0.36, 0.085), (0.05, 0.11), (-0.12, 0.165), (-0.30, 0.165), (-0.34, 0.12)][::-1], (0, 0, s * 0.10), (1, 0, 0), (0, 1, 0), 0.001, "Red")
        p.rod((0.33, 0.045, s * 0.10 - 0.02), (0.33, 0.045, s * 0.10 + 0.02), 0.045, "Steel", 18, 0.005)
        p.rod((-0.30, 0.045, s * 0.135 - 0.02), (-0.30, 0.045, s * 0.135 + 0.02), 0.045, "Steel", 18, 0.005)
    p.box((0.02, 0.055, 0), (0.60, 0.03, 0.18), "Red", 0.004)
    p.box((0.10, 0.115, 0), (0.46, 0.04, 0.09), "Red", 0.01, 0, 6)
    p.lathe((0.30, 0.135, 0), (0, 1, 0), [(0.045, 0), (0.055, 0.008), (0.055, 0.022), (0.05, 0.024)], "Rubber", 20)
    p.rod((-0.10, 0.12, 0), (-0.28, 0.12, 0), 0.04, "Steel", 16, 0.006)
    p.rod((-0.27, 0.14, 0), (-0.42, 0.98, 0), 0.016, "Chrome", 12)
    p.rod((-0.41, 0.90, 0), (-0.442, 1.10, 0), 0.022, "Black", 14, 0.005)
    p.move(start, c, turn)


def axle_stand(p, c, turn=0.0):
    start = len(p.v)
    for sx in (-1, 1):
        for sz in (-1, 1):
            p.rod((sx * 0.10, 0.0, sz * 0.10), (sx * 0.025, 0.27, sz * 0.025), 0.011, "Red", 8)
        p.box((sx * 0.10, 0.02, 0), (0.02, 0.02, 0.20), "Red", 0.003)
        p.box((0, 0.02, sx * 0.10), (0.20, 0.02, 0.02), "Red", 0.003)
    p.box((0, 0.29, 0), (0.065, 0.06, 0.065), "Red", 0.006)
    p.box((0, 0.36, 0), (0.03, 0.12, 0.022), "Steel", 0.003)
    p.plate([(-0.055, 0.045), (-0.055, 0.02), (-0.02, 0), (0.02, 0), (0.055, 0.02), (0.055, 0.045), (0.035, 0.018), (-0.035, 0.018)], (0, 0.415, -0.02), (1, 0, 0), (0, 1, 0), 0.04, "Steel")
    p.move(start, c, turn)


def stool(p, c):
    x, y, z = c
    p.lathe((x, y + 0.60, z), (0, 1, 0), [(0.13, 0), (0.17, 0.010), (0.175, 0.03), (0.165, 0.055), (0.10, 0.064), (0, 0.064)], "Leather", 28)
    p.lathe((x, y + 0.585, z), (0, 1, 0), [(0.14, 0), (0.14, 0.016)], "Iron", 24)
    for k in range(4):
        t = math.pi / 4 + k * math.pi / 2
        p.rod((x + 0.10 * math.cos(t), y + 0.59, z + 0.10 * math.sin(t)), (x + 0.19 * math.cos(t), y, z + 0.19 * math.sin(t)), 0.012, "Iron", 10)
    p.ring((x, y + 0.22, z), (0, 1, 0), 0.155, 0.009, "Iron", 28, 8)


def compressor(p, c, turn=0.0):
    start = len(p.v)
    p.lathe((-0.45, 0.32, 0), (1, 0, 0), [(0.02, 0), (0.11, 0.015), (0.165, 0.06), (0.18, 0.12), (0.18, 0.78), (0.165, 0.84), (0.11, 0.885), (0.02, 0.90)], "Sage", 32)
    p.box((0, 0.515, 0), (0.56, 0.02, 0.26), "Iron", 0.004)
    p.rod((-0.26, 0.62, 0), (0.0, 0.62, 0), 0.09, "Iron", 24, 0.012)
    p.box((0.15, 0.62, 0), (0.16, 0.20, 0.17), "Alu", 0.012)
    for k in range(6):
        p.box((0.15, 0.65 + k * 0.026, 0), (0.20, 0.010, 0.21), "Alu", 0.002)
    p.lathe((0.24, 0.62, 0), (1, 0, 0), [(0.10, 0), (0.105, 0.01), (0.105, 0.03), (0.09, 0.034)], "Black", 24)
    p.tube(bend([(0.15, 0.80, 0.08), (0.15, 0.80, 0.16), (0.30, 0.60, 0.17), (0.30, 0.44, 0.13)], 0.05), 0.008, "Brass", 8)
    p.rod((-0.30, 0.50, 0.09), (-0.30, 0.60, 0.13), 0.010, "Brass", 8)
    k = len(p.v)
    p.lathe((0, 0, 0), (0, 0, 1), [(0.045, 0), (0.045, 0.025)], "Black", 20)
    label(p, "gauge", (0, 0, 0.0255), 0.085)
    p.move(k, (-0.30, 0.63, 0.12))
    for s in (-1, 1):
        p.rod((0.30, 0.10, s * 0.20 - 0.02), (0.30, 0.10, s * 0.20 + 0.02), 0.10, "Rubber", 22, 0.012)
        p.rod((0.30, 0.10, s * 0.20 - 0.022), (0.30, 0.10, s * 0.20 + 0.022), 0.05, "Steel", 16)
        p.box((-0.32, 0.08, s * 0.11), (0.03, 0.16, 0.03), "Iron", 0.003)
    p.move(start, c, turn)


def reel(p, u, y, mat="Sage"):
    """Air hose on the wall, its end hanging."""
    p.box((u, y, 0.04), (0.10, 0.30, 0.08), "Iron", 0.006)
    for z in (0.08, 0.215):
        p.lathe((u, y, z), (0, 0, 1), [(0.21, 0), (0.215, 0.006), (0.21, 0.012), (0.14, 0.013)], mat, 32)
    for k in range(5):
        for r in (0.10, 0.135, 0.165):
            p.ring((u, y, 0.105 + k * 0.024), (0, 0, 1), r, 0.0125, "Amber", 24, 6)
    p.lathe((u, y, 0.225), (0, 0, 1), [(0.035, 0), (0.035, 0.03), (0.02, 0.035)], "Steel", 16)
    p.tube(bend([(u + 0.16, y, 0.15), (u + 0.17, y - 0.40, 0.14), (u + 0.12, y - 0.72, 0.12), (u + 0.02, y - 0.62, 0.10)], 0.14), 0.0115, "Amber", 7)
    p.rod((u + 0.02, y - 0.62, 0.10), (u - 0.03, y - 0.55, 0.09), 0.013, "Brass", 10)


def radio(p, c, turn=0.0):
    start = len(p.v)
    p.box((0, 0.10, 0), (0.36, 0.19, 0.12), "Oak", 0.012)
    label(p, "radio", (0, 0.10, 0.0605), 0.34)
    for x in (0.075, 0.135):
        p.lathe((x, 0.055, 0.06), (0, 0, 1), [(0.018, 0), (0.018, 0.014), (0.014, 0.017)], "Brass", 16)
    p.tube(bend([(-0.15, 0.19, 0), (-0.15, 0.225, 0), (0.15, 0.225, 0), (0.15, 0.19, 0)], 0.02), 0.007, "Leather", 8)
    p.rod((0.15, 0.19, -0.03), (0.30, 0.52, -0.05), 0.0025, "Chrome", 6)
    p.move(start, c, turn)


def rack(p, u0, u1, levels, depth):
    """Oak shelves on steel uprights."""
    top = levels[-1]
    for u in (u0 + 0.02, (u0 + u1) / 2, u1 - 0.02):
        for z in (0.03, depth - 0.02):
            p.box((u, (top + 0.05) / 2, z), (0.035, top + 0.05, 0.035), "Iron", 0.003)
    for y in levels:
        p.box(((u0 + u1) / 2, y, depth / 2), (u1 - u0 + 0.02, 0.032, depth + 0.02), "Oak", 0.004)


def lockers(p, u, y, n=3, mat="Sage"):
    for k in range(n):
        x = u + k * 0.40
        p.box((x, y + 0.95, 0.24), (0.395, 1.80, 0.44), mat, 0.006)
        p.box((x, y + 0.95, 0.466), (0.365, 1.76, 0.014), mat, 0.004)
        for q in range(4):
            for b in (1.62, 0.24):
                p.box((x, y + b + q * 0.028, 0.474), (0.20, 0.009, 0.004), "Black", 0.0)
        p.box((x + 0.145, y + 1.0, 0.485), (0.018, 0.10, 0.022), "Chrome", 0.004)
        p.box((x, y + 1.50, 0.4745), (0.10, 0.045, 0.004), "Brass", 0.0)
    for k in (0, n - 1):
        for s in (-1, 1):
            p.box((u + k * 0.40 + s * 0.17, y + 0.02, 0.24), (0.03, 0.06, 0.40), "Iron", 0.0)


def outline(u, y, long):
    """The car drawn with a glass tube, nose to the left. Returns the paths, in the plane of the wall."""
    data = json.load(open(".build/garage/outline.json"))
    s = long / 4.15
    top = [q for q in data["top"] if -2.02 < q[0] < 2.02]
    # roof line lowered on the sill between the wheels, an arch over each of them
    keep = [q for i, q in enumerate(top) if i % 5 == 0 or i == len(top) - 1]
    arch = lambda x0: [(x0 + 0.37 * math.cos(math.radians(a)), 0.31 + 0.37 * math.sin(math.radians(a))) for a in range(180, -1, -15)]
    low = [(-2.0, 0.27)] + [(x, max(z, 0.27)) for x, z in arch(-1.2135)] + [(x, max(z, 0.27)) for x, z in arch(1.2975)] + [(1.96, 0.30)]
    body = [tuple(q) for q in keep] + low[::-1]
    glass = [(-0.80, 0.97), (-0.38, 1.21), (-0.10, 1.29), (0.66, 1.30), (1.10, 1.24), (1.30, 0.98)]
    place = lambda path: [(u + a * s, y + b * s, 0.05) for a, b in path]
    ring = lambda x0, r: [(x0 + r * math.cos(math.radians(a)), 0.31 + r * math.sin(math.radians(a))) for a in range(0, 360, 15)]
    return [place(body), place(glass)], [place(ring(-1.2135, 0.30)), place(ring(1.2975, 0.30))]


# ---------------------------------------------------------------- the room
def openings(p, holes):
    """Wall of the door, with its reveals."""
    us = sorted({-W, W, *[h[0] for h in holes], *[h[1] for h in holes]})
    ys = sorted({0.0, H, *[h[2] for h in holes], *[h[3] for h in holes]})
    for a, b in zip(us, us[1:]):
        for c, d in zip(ys, ys[1:]):
            if not any(h[0] <= a and b <= h[1] and h[2] <= c and d <= h[3] for h in holes):
                p.quad((a, c, 0), (b, c, 0), (b, d, 0), (a, d, 0), "Wall")


def bench_wall(p, lamps, neon):
    """Left of the car: calm where the menu is written, then the bench and its tools, and the shelves at the front."""
    a, b, depth, top = 1.30, 6.42, 0.70, 0.93
    p.box(((a + b) / 2, top - 0.03, depth / 2 + 0.02), (b - a + 0.06, 0.06, depth + 0.06), "Oak", 0.010)
    for u in (a + 0.05, 2.28, 3.78, 4.70, b - 0.05):
        p.box((u, (top - 0.06) / 2, depth - 0.05), (0.09, top - 0.06, 0.09), "Oak", 0.006)
    p.box(((a + b) / 2, top - 0.115, depth - 0.045), (b - a - 0.05, 0.11, 0.035), "Oak", 0.004)
    drawers(p, a + 0.12, 2.22, depth - 0.09, 0.06, 0.80, [1, 1, 1.4, 1.9], "Sage", "Sage")
    drawers(p, 3.84, 4.64, depth - 0.09, 0.06, 0.80, [1, 1, 1.4, 1.9], "Sage", "Sage", opened=(0, 0.30))
    for k, u in enumerate((5.17, 5.97)):
        p.box((u, 0.43, 0.32), (0.79, 0.74, 0.56), "Sage", 0.006)
        p.box((u, 0.43, 0.606), (0.74, 0.69, 0.018), "Sage", 0.005)
        p.box((u + (0.30 if k == 0 else -0.30), 0.60, 0.622), (0.016, 0.14, 0.018), "Brass", 0.004)
    p.box((3.03, 0.22, 0.34), (1.42, 0.03, 0.56), "Oak", 0.004)
    crate(p, (2.62, 0.236, 0.36), (0.46, 0.26, 0.40))
    label(p, "DURITES", (2.62, 0.37, 0.5615), 0.16)
    crate(p, (3.30, 0.236, 0.36), (0.56, 0.26, 0.40))
    label(p, "FREINS", (3.30, 0.37, 0.5615), 0.16)
    p.lathe((3.36, 0.26, 0.34), (0, 1, 0), [(0.12, 0), (0.125, 0.004), (0.125, 0.25), (0.12, 0.254), (0.07, 0.254), (0.066, 0.275), (0.03, 0.275)], "Steel", 28)
    for i in range(4):
        p.lathe((2.50 + i * 0.085, 0.25, 0.32), (0, 1, 0), [(0.03, 0), (0.03, 0.30 + (i % 2) * 0.05), (0.022, 0.30 + (i % 2) * 0.05), (0.022, 0.2)], "Rubber", 14)

    # on the bench, from the end that shows
    vice(p, (1.66, top, 0.52))
    p.box((2.52, top + 0.003, 0.42), (0.74, 0.006, 0.46), "Mat", 0.0)
    head(p, (2.44, top + 0.006, 0.40), 6)
    p.box((2.98, top + 0.018, 0.34), (0.075, 0.036, 0.40), "Oak", 0.004)  # valves in order
    for i in range(8):
        z = 0.17 + i * 0.048
        p.rod((2.98, top + 0.03, z), (2.98, top + 0.125, z), 0.0035, "Chrome", 8)
        p.lathe((2.98, top + 0.125, z), (0, 1, 0), [(0.0035, 0), (0.007, 0.008), (0.018 if i % 2 else 0.015, 0.014), (0.018 if i % 2 else 0.015, 0.017)], "Chrome", 14)
    p.rod((2.18, top + 0.018, 0.66), (2.66, top + 0.018, 0.69), 0.011, "Chrome", 10)
    p.rod((2.52, top + 0.018, 0.682), (2.68, top + 0.018, 0.692), 0.015, "Black", 12, 0.004)
    p.lathe((3.20, top, 0.50), (0, 1, 0), [(0.07, 0), (0.075, 0.006), (0.075, 0.024), (0.07, 0.024), (0.066, 0.008), (0, 0.008)], "Steel", 28)
    for i in range(7):
        t = i * 2.4
        p.lathe((3.20 + 0.035 * math.cos(t), top + 0.008, 0.50 + 0.035 * math.sin(t)), (0.2, 1, 0.1), [(0.009, 0), (0.009, 0.008), (0.005, 0.009), (0.005, 0.02)], "Brass" if i % 3 else "Chrome", 6)
    p.lathe((1.98, top, 0.24), (0, 1, 0), [(0.036, 0), (0.040, 0.004), (0.041, 0.09), (0.037, 0.09), (0.035, 0.012), (0, 0.012)], "White", 22)
    p.ring((2.03, top + 0.047, 0.24), (0, 0, 1), 0.024, 0.005, "White", 16, 6)
    # open manual
    for s in (-1, 1):
        p.box((3.52 + s * 0.085, top + 0.010, 0.44), (0.165, 0.012, 0.23), "Paper", 0.003, 0, s * -4)
    p.box((3.52, top + 0.004, 0.44), (0.36, 0.006, 0.25), "Navy", 0.001)
    # jars of bolts and the small drawers
    for i, fill in enumerate(("Steel", "Brass", "Steel", "Iron", "Brass", "Steel")):
        jar(p, (3.98 + i * 0.105, top, 0.12), fill)
    p.box((4.98, top + 0.17, 0.13), (0.52, 0.34, 0.20), "Iron", 0.006)
    for r in range(5):
        for c in range(6):
            x, y = 4.98 - 0.205 + c * 0.082, top + 0.045 + r * 0.063
            p.box((x, y, 0.236), (0.074, 0.055, 0.014), "Amber" if (r * 5 + c * 3) % 11 == 0 else "Sage", 0.003)
            p.box((x, y - 0.008, 0.248), (0.022, 0.008, 0.012), "Brass", 0.0)
    radio(p, (5.62, top, 0.24), -10)
    # bench grinder
    p.box((6.12, top + 0.035, 0.30), (0.16, 0.07, 0.16), "Iron", 0.01)
    p.rod((6.03, top + 0.13, 0.30), (6.21, top + 0.13, 0.30), 0.062, "Sage", 22, 0.014)
    for s in (-1, 1):
        p.rod((6.12 + s * 0.12, top + 0.13, 0.30), (6.12 + s * 0.145, top + 0.13, 0.30), 0.075, "Rag", 24)
        p.lathe((6.12 + s * 0.112, top + 0.13, 0.30), (s, 0, 0), [(0.084, 0), (0.084, 0.04), (0.07, 0.042)], "Iron", 24)
    # articulated lamp
    p.lathe((3.74, top, 0.22), (0, 1, 0), [(0.075, 0), (0.078, 0.008), (0.06, 0.02), (0.015, 0.03), (0.012, 0.05)], "Red", 24)
    p.tube([(3.74, top + 0.04, 0.22), (3.80, top + 0.36, 0.17)], 0.008, "Chrome", 8)
    p.tube([(3.80, top + 0.36, 0.17), (3.52, top + 0.55, 0.34)], 0.008, "Chrome", 8)
    k = len(p.v)
    p.lathe((0, 0, 0), (0, -1, 0), [(0.02, -0.04), (0.03, -0.03), (0.034, 0.02), (0.075, 0.095), (0.078, 0.10)], "Red", 24, caps=False)
    p.lathe((0, 0, 0), (0, -1, 0), [(0.074, 0.099), (0.03, 0.03), (0.0, 0.026)], "White", 24, caps=False)
    p.move(k, (3.50, top + 0.55, 0.36), 0, (0, 0, 1), -14)
    k = len(lamps.v)
    lamps.lathe((0, -0.05, 0), (0, -1, 0), [(0.015, 0), (0.026, 0.012), (0.018, 0.032), (0, 0.038)], "Task", 12)
    lamps.move(k, (3.50, top + 0.55, 0.36), 0, (0, 0, 1), -14)

    board(p, 1.50, 5.02, 1.23, 2.09)
    for u in (1.95, 3.26, 4.57):
        swan(p, u, 2.24)
        bulb(lamps, u, 2.24)
    frame(p, "sign", 5.84, 1.98, 0.92, "Iron", 0.006)
    # glass tube drawing of the car over the board
    paths, rings = outline(3.26, 2.50, 2.15)
    for path in paths:
        neon.tube(path, 0.0085, "Neon", 6, True)
    for path in rings:
        neon.tube(path, 0.0085, "Neon", 6, True)
    for path in paths + rings:
        for q in path[:: max(1, len(path) // 4)]:
            p.rod((q[0], q[1], 0), (q[0], q[1], 0.045), 0.006, "Iron", 6)
    p.box((4.62, 2.62, 0.03), (0.16, 0.09, 0.06), "Iron", 0.006)
    p.tube(bend([(4.32, 2.62, 0.04), (4.55, 2.62, 0.03)], 0.02), 0.005, "Black", 6)
    # switches and pipe, the only things on the calm part
    p.tube(bend([(1.12, 1.30, 0.022), (1.12, 3.02, 0.022), (-2.70, 3.02, 0.022), (-2.70, 1.62, 0.022)], 0.07), 0.011, "Steel", 8)
    p.box((1.12, 1.27, 0.025), (0.09, 0.14, 0.05), "Iron", 0.008)
    p.box((1.12, 1.285, 0.053), (0.022, 0.045, 0.012), "White", 0.004)
    stool(p, (3.10, 0, 1.12))
    # a wheel leaning by the bench
    spare(p, "wheel3", (0.86, 0.0, 0.24), 0, -15, 11)

    # front: shelves, tyres, chest
    levels = (0.16, 0.72, 1.24, 1.72, 2.16)
    u0, u1 = -5.42, -3.02
    rack(p, u0, u1, levels, 0.46)
    y = levels[0] + 0.016
    jerry(p, (-5.18, y, 0.24), "Sage", 90); jerry(p, (-4.96, y, 0.24), "Red", 90); jerry(p, (-4.74, y, 0.24), "Sage", 90)
    spare(p, "wheel1", (-3.74, y, 0.24), 0, 0, 20, "Gold")
    crate(p, (-4.36, y, 0.24), (0.42, 0.30, 0.38))
    p.lathe((-3.24, y, 0.24), (0, 1, 0), [(0.125, 0), (0.13, 0.008), (0.115, 0.34), (0.12, 0.345)], "Steel", 24)
    y = levels[1] + 0.016
    for i, (name, mat) in enumerate((("HUILE", "Iron"), ("HUILE", "Iron"), ("HUILE", "Iron"), ("ANTIGEL", "Navy"), ("ANTIGEL", "Navy"), ("DOT4", "Red"))):
        can(p, (-5.28 + i * 0.165, y, 0.30), 0.070, 0.24, mat, name)
        can(p, (-5.28 + i * 0.165, y, 0.13), 0.070, 0.24, mat)
    for i, name in enumerate(("PHARES", "JOINTS")):
        p.box((-3.98 + i * 0.52, y + 0.13, 0.24), (0.47, 0.26, 0.38), "Card", 0.006)
        label(p, name, (-3.98 + i * 0.52, y + 0.15, 0.4312), 0.24)
    p.box((-3.98, y + 0.262, 0.24), (0.47, 0.006, 0.07), "Rag", 0.0)
    y = levels[2] + 0.016
    for i in range(8):
        jar(p, (-5.27 + i * 0.125, y, 0.30), ("Steel", "Brass", "Iron", "Steel", "Navy", "Brass", "Steel", "Red")[i], 0.05, 0.14)
        if i % 2 == 0:
            jar(p, (-5.22 + i * 0.125, y, 0.14), "Brass", 0.05, 0.14)
    for i in range(7):
        spray(p, (-4.10 + i * 0.078, y, 0.32), ("Red", "Navy", "Amber", "Sage", "Black", "White", "Red")[i], "White" if i % 2 else "Black")
    for i, mat in enumerate(("Red", "Navy", "Paper", "Sage", "Leather", "Navy", "Amber")):  # manuals
        h = 0.27 + (i * 5 % 4) * 0.015
        p.box((-3.44 + i * 0.047, y + h / 2, 0.26), (0.040, h, 0.21), mat, 0.003)
    y = levels[3] + 0.016
    for i, name in enumerate(("M6", "M8", "ECROUS", "RONDELLES", "FUSIBLES", "AMPOULES")):
        x = -5.22 + i * 0.225
        p.box((x, y + 0.075, 0.24), (0.21, 0.15, 0.36), "Card", 0.005)
        label(p, name, (x, y + 0.08, 0.4212), 0.16)
    p.box((-3.55, y + 0.11, 0.24), (0.62, 0.22, 0.30), "Iron", 0.012)  # old tool case
    p.box((-3.55, y + 0.225, 0.24), (0.20, 0.016, 0.03), "Leather", 0.004)
    for s in (-1, 1):
        p.box((-3.55 + s * 0.2, y + 0.15, 0.394), (0.04, 0.06, 0.012), "Brass", 0.002)
    y = levels[4] + 0.016
    crate(p, (-5.0, y, 0.24), (0.62, 0.26, 0.38))
    p.box((-4.28, y + 0.12, 0.24), (0.56, 0.24, 0.38), "Card", 0.006)
    label(p, "DIVERS", (-4.28, y + 0.13, 0.4312), 0.24)
    for i in range(2):  # bobbins of cable
        p.lathe((-3.70 + i * 0.32, y + 0.13, 0.12), (0, 0, 1), [(0.13, 0), (0.13, 0.014), (0.08, 0.016), (0.08, 0.17), (0.13, 0.172), (0.13, 0.186), (0.03, 0.187)], "Pine", 26)
        for k in range(6):
            p.ring((-3.70 + i * 0.32, y + 0.13, 0.15 + k * 0.023), (0, 0, 1), 0.092, 0.0125, "Red" if i else "Black", 22, 6)
    # winter set in the corner, under the motto
    for k in range(4):
        start = len(p.v)
        spare(p, "wheel2", (0, 0, 0), spin=k * 31)
        p.move(start, (-6.18, 0.105 + k * 0.212, 0.42 + 0.312), 0, (1, 0, 0), -90)
    frame(p, "motto", -6.16, 1.86, 0.66)


def door_wall(p, lamps):
    """Behind the car: the sectional door between two factory windows."""
    a, b, c, d = DOOR
    for s in (-1, 1):
        p.box((s * (b + 0.045), d / 2, 0.05), (0.09, d, 0.10), "Iron", 0.006)
        p.box((s * (b - 0.02), d / 2 + 0.05, 0.02), (0.05, d + 0.1, 0.05), "Steel", 0.004)
    p.box((0, d + 0.05, 0.05), (b - a + 0.20, 0.10, 0.10), "Iron", 0.006)
    n = 5
    h = (d - 0.02) / n
    for k in range(n):
        y = 0.015 + h * (k + 0.5)
        if k == n - 2:
            for q in range(5):  # glazed section
                p.box((a + 0.05 + q * (b - a - 0.10) / 4, y, -0.02), (0.10, h - 0.006, 0.045), "Sage", 0.005)
            for s in (-1, 1):
                p.box((0, y + s * (h / 2 - 0.045), -0.02), (b - a, 0.084, 0.045), "Sage", 0.005)
            continue
        p.box((0, y, -0.02), (b - a, h - 0.008, 0.045), "Sage", 0.006)
        for q in range(1, 4):
            p.box((0, y - h / 2 + h * q / 4, 0.0045), (b - a - 0.08, 0.018, 0.006), "Sage", 0.003)
        for q in (-1.0, 0.0, 1.0):
            p.box((q, y + h / 2, 0.006), (0.05, 0.10, 0.008), "Steel", 0.002)
    p.box((0, 0.42, 0.022), (0.22, 0.035, 0.035), "Steel", 0.006)
    p.rod((-1.62, d + 0.26, 0.14), (1.62, d + 0.26, 0.14), 0.016, "Steel", 12)
    for s in (-1, 1):  # springs
        p.lathe((s * 0.12, d + 0.26, 0.14), (s, 0, 0), [(0.034 + 0.005 * (k % 2), k * 0.02) for k in range(56)], "Iron", 12)
    for hole in WINDOWS:
        u0, u1, y0, y1 = hole
        mid = (u0 + u1) / 2
        for i in range(5):
            w = 0.055 if i in (0, 4) else 0.026
            p.box((u0 + (u1 - u0) * i / 4, (y0 + y1) / 2, -0.10), (w, y1 - y0, 0.05), "Iron", 0.004)
        for i in range(4):
            w = 0.055 if i in (0, 3) else 0.026
            p.box((mid, y0 + (y1 - y0) * i / 3, -0.10), (u1 - u0, w, 0.05), "Iron", 0.004)
        for s, u in ((1, u0), (-1, u1)):
            q = [(u, y0, 0), (u, y0, -0.13), (u, y1, -0.13), (u, y1, 0)]
            p.add(q, [(0, 1, 2, 3) if s < 0 else (3, 2, 1, 0)], "Lime")
        p.quad((u0, y1, 0), (u1, y1, 0), (u1, y1, -0.13), (u0, y1, -0.13), "Lime")
        p.box((mid, y0 - 0.02, 0.02), (u1 - u0 + 0.16, 0.045, 0.30), "Oak", 0.006)
        p.box((mid, y1 + 0.07, 0.012), (u1 - u0 + 0.24, 0.14, 0.03), "Oak", 0.004)
    for k, name in enumerate(("plate1", "plate0", "plate2")):
        p.box((-0.62 + k * 0.62, 3.06, 0.006), (0.53, 0.116, 0.010), "Black", 0.002)
        label(p, name, (-0.62 + k * 0.62, 3.06, 0.0115), 0.52)
    # on the sill
    for u, mat in ((-4.45, "Red"), (-4.36, "Sage"), (-2.42, "Amber")):
        spray(p, (u, 1.3225, 0.06), mat)
    p.lathe((-2.66, 1.3225, 0.06), (0, 1, 0), [(0.045, 0), (0.06, 0.10), (0.066, 0.10), (0.066, 0.115), (0.056, 0.112)], "Terracotta", 20)
    for k in range(22):  # a plant that forgives
        t, r = k * 2.4, 0.025 + 0.004 * k
        tip = (-2.66 + (r + 0.06) * math.cos(t), 1.43 + 0.20 - 0.004 * k, 0.06 + (r + 0.05) * math.sin(t))
        base = (-2.66 + r * 0.3 * math.cos(t), 1.42, 0.06 + r * 0.3 * math.sin(t))
        side = Vector((-math.sin(t), 0, math.cos(t))) * 0.011
        mid = (Vector(base) + Vector(tip)) / 2 + Vector((0, 0.03, 0))
        q = [Vector(base), mid - side, Vector(tip), mid + side]
        p.add(q + q, [(0, 1, 2, 3), (7, 6, 5, 4)], "Leaf")
    # under the left window: drum, oil change kit
    p.lathe((-2.52, 0, 0.36), (0, 1, 0), [(0.285, 0), (0.29, 0.02), (0.283, 0.03), (0.283, 0.27), (0.294, 0.285), (0.283, 0.30), (0.283, 0.56), (0.294, 0.575), (0.283, 0.59), (0.283, 0.85), (0.29, 0.865), (0.285, 0.88), (0.275, 0.88), (0.272, 0.868), (0, 0.868)], "Navy", 36)
    p.lathe((-2.42, 0.868, 0.46), (0, 1, 0), [(0.028, 0), (0.028, 0.016), (0.022, 0.018)], "Steel", 14)
    p.box((-3.42, 0.30, 0.27), (0.98, 0.60, 0.46), "Oak", 0.010)
    p.box((-3.42, 0.30, 0.506), (0.90, 0.52, 0.016), "Pine", 0.004)
    p.box((-3.42, 0.54, 0.52), (0.14, 0.02, 0.024), "Iron", 0.004)
    jerry(p, (-3.70, 0.60, 0.27), "Red", 8)
    p.lathe((-3.28, 0.60, 0.26), (0, 1, 0), [(0.05, 0), (0.055, 0.01), (0.055, 0.14), (0.02, 0.19), (0.016, 0.20)], "Brass", 20)
    p.tube(bend([(-3.24, 0.72, 0.26), (-3.16, 0.80, 0.26), (-3.08, 0.86, 0.27)], 0.03), 0.006, "Brass", 8)
    p.lathe((-1.92, 0.30, 0.10), (0, 1, 0), [(0.066, 0), (0.07, 0.015), (0.07, 0.36), (0.045, 0.42), (0.022, 0.44), (0.022, 0.49)], "Red", 20)
    p.box((-1.92, 0.81, 0.11), (0.026, 0.04, 0.12), "Black", 0.006)
    p.lathe((-1.92, 0.42, 0.10), (0, 1, 0), [(0.071, 0), (0.071, 0.14)], "Paper", 20)
    p.box((-1.92, 1.25, 0.006), (0.16, 0.16, 0.008), "Red", 0.002)
    trolley(p, (-1.02, 0, 2.05), 24)
    for u in (-1.84, 1.84):  # one lamp on each side of the door
        swan(p, u, 2.36); bulb(lamps, u, 2.36)
    # right of the door: stands, broom, jack
    compressor(p, (3.95, 0, 0.42), 4)
    axle_stand(p, (2.55, 0, 0.34), 8); axle_stand(p, (2.86, 0, 0.30), -14)
    axle_stand(p, (2.60, 0, 0.66), 30)
    p.rod((1.92, 0.10, 0.22), (1.96, 1.52, 0.035), 0.012, "Pine", 10)
    p.box((1.92, 0.07, 0.24), (0.36, 0.10, 0.07), "Oak", 0.008)
    p.box((1.92, 0.022, 0.24), (0.35, 0.044, 0.05), "Black", 0.0)


def plan_wall(p, lamps):
    """In front of the nose, lit by the headlamps: the drawing of the car, the engine out of its bay."""
    u, y, w = 2.05, 2.02, 2.05
    frame(p, "plan", u, y, w, "Oak", 0.035)
    # picture lamp
    top = y + w * 1252 / 2048 / 2 + 0.05
    p.tube(bend([(u, top + 0.02, 0.0), (u, top + 0.16, 0.06), (u, top + 0.16, 0.20)], 0.06), 0.008, "Brass", 8)
    p.lathe((u - 0.42, top + 0.155, 0.20), (1, 0, 0), [(0.028, 0), (0.030, 0.004), (0.030, 0.836), (0.028, 0.84)], "Brass", 16)
    lamps.box((u, top + 0.128, 0.20), (0.76, 0.012, 0.03), "Task", 0.0)
    frame(p, "evening", 3.70, 2.02, 0.72)
    frame(p, "order", 4.58, 2.02, 0.72)
    reel(p, 0.52, 2.10)
    # long low cabinet
    p.box((2.10, 0.44, 0.27), (2.50, 0.80, 0.48), "Oak", 0.008)
    p.box((2.10, 0.02, 0.27), (2.42, 0.06, 0.42), "Black", 0.0)
    p.box((2.10, 0.86, 0.28), (2.60, 0.045, 0.56), "Oak", 0.008)
    for k in range(4):
        x = 2.10 - 0.93 + k * 0.62
        p.box((x, 0.44, 0.518), (0.59, 0.72, 0.018), "Pine", 0.005)
        p.box((x + (0.24 if k % 2 == 0 else -0.24), 0.50, 0.534), (0.014, 0.13, 0.016), "Iron", 0.004)
    crate(p, (1.20, 0.883, 0.28), (0.44, 0.22, 0.34))
    for i in range(3):
        p.lathe((1.08 + i * 0.12, 0.90, 0.28), (0, 1, 0), [(0.045, 0), (0.048, 0.01), (0.048, 0.26), (0.03, 0.29), (0.022, 0.30)], ("Navy", "Iron", "Navy")[i], 16)
    spare(p, "wheel0", (0.42, 0.0, 0.24), 0, -15, 9)
    head(p, (2.75, 0.883, 0.28), -8)
    can(p, (3.16, 0.883, 0.26), 0.07, 0.25, "Iron", "HUILE")
    can(p, (3.31, 0.883, 0.22), 0.06, 0.20, "Red", "DOT4")
    engine(p, (4.10, 0, 1.18), -28)
    # by the lounge side: lockers, jack, creeper
    lockers(p, -4.95, 0.0, 3)
    p.box((-4.75, 1.99, 0.25), (0.52, 0.24, 0.36), "Card", 0.006, 5)
    crate(p, (-4.22, 1.87, 0.25), (0.36, 0.22, 0.34))
    frame(p, "threads", -3.05, 1.92, 0.66)
    jack(p, (-2.75, 0, 0.62), 12)
    p.box((-1.72, 0.62, 0.13), (0.44, 1.14, 0.030), "Red", 0.010)  # creeper, upright
    p.box((-1.72, 1.02, 0.155), (0.34, 0.24, 0.035), "Black", 0.014)
    p.box((-1.72, 0.52, 0.152), (0.36, 0.60, 0.020), "Black", 0.010)
    for x in (-0.19, 0.19):
        for yy in (0.10, 1.12):
            p.rod((-1.72 + x, yy, 0.075), (-1.72 + x, yy, 0.105), 0.028, "Black", 14)
    for k in range(3):  # tyres
        start = len(p.v)
        spare(p, "wheel0", (0, 0, 0), spin=k * 40)
        p.move(start, (-0.72, 0.105 + k * 0.212, 0.40 + 0.312), 0, (1, 0, 0), -90)


def lounge_wall(p, lamps):
    """Driver side: a seat of the car as an armchair, the four rims as trophies."""
    for (w, d), y, mat in (((2.30, 1.55), 0.007, "Rug"), ((2.10, 1.35), 0.012, "RugIn")):
        p.quad((-1.0 - w / 2, y, 1.02 + d / 2), (-1.0 + w / 2, y, 1.02 + d / 2), (-1.0 + w / 2, y, 1.02 - d / 2), (-1.0 - w / 2, y, 1.02 - d / 2), mat)
    # the seat on its oak base
    for s in (-1, 1):
        p.box((-1.25 + s * 0.22, 0.07, 0.72), (0.06, 0.09, 0.62), "Oak", 0.006)
    p.box((-1.25, 0.128, 0.72), (0.56, 0.03, 0.60), "Oak", 0.006)
    spare(p, "seat", (-1.25, 0.143, 0.72), 6)
    p.box((-0.42, 0.24, 0.62), (0.50, 0.44, 0.40), "Pine", 0.008)
    radio(p, (-0.46, 0.46, 0.56), 12)
    p.lathe((-0.24, 0.46, 0.74), (0, 1, 0), [(0.036, 0), (0.040, 0.004), (0.041, 0.09), (0.037, 0.09), (0.035, 0.012), (0, 0.012)], "Sage", 22)
    # floor lamp made of a damper spring
    p.lathe((-1.92, 0.014, 0.46), (0, 1, 0), [(0.13, 0), (0.135, 0.02), (0.05, 0.028), (0.016, 0.03), (0.016, 1.46)], "Iron", 24)
    turns = 7
    p.tube([(-1.92 + 0.062 * math.cos(t), 0.05 + 0.34 * t / (turns * math.tau), 0.46 + 0.062 * math.sin(t)) for t in (k * turns * math.tau / 90 for k in range(91))], 0.0075, "Red", 6)
    p.lathe((-1.92, 1.46, 0.46), (0, 1, 0), [(0.20, 0), (0.13, 0.26)], "Linen", 28, caps=False)
    p.lathe((-1.92, 1.46, 0.46), (0, 1, 0), [(0.128, 0.258), (0.198, 0.002)], "Linen", 28, caps=False)
    lamps.lathe((-1.92, 1.50, 0.46), (0, 1, 0), [(0.02, 0), (0.04, 0.04), (0.02, 0.09)], "Task", 12)
    frame(p, "evening", -0.66, 1.84, 0.62)
    frame(p, "order", -1.42, 1.84, 0.62)
    p.dial((-3.35, 2.35, 0.046), 0.25, PRINTS["clock"])
    p.ring((-3.35, 2.35, 0.03), (0, 0, 1), 0.262, 0.022, "Iron", 40, 8)
    p.lathe((-3.35, 2.35, 0.0), (0, 0, 1), [(0.262, 0), (0.262, 0.044)], "White", 40)
    # trophies
    for k, (name, mat) in enumerate((("wheel0", "Rim"), ("wheel1", "Gold"), ("wheel2", "Rim"), ("wheel3", "Iron"))):
        start = len(p.v)
        spare(p, name, (0, 0, 0), spin=k * 17, paint=mat)
        p.move(start, (1.42 + k * 0.86, 1.62, 0.14))
    p.box((2.71, 0.50, 0.28), (3.40, 0.055, 0.44), "Oak", 0.008)  # bench seat, boots and boxes below
    for u in (1.12, 2.71, 4.30):
        p.box((u, 0.24, 0.28), (0.06, 0.47, 0.38), "Iron", 0.004)
    crate(p, (1.70, 0, 0.28), (0.50, 0.28, 0.36)); crate(p, (3.40, 0, 0.28), (0.50, 0.28, 0.36))
    p.box((2.28, 0.13, 0.28), (0.44, 0.26, 0.34), "Card", 0.006)
    p.box((3.98, 0.12, 0.28), (0.40, 0.24, 0.34), "Card", 0.006)
    p.box((2.2, 0.545, 0.28), (0.36, 0.035, 0.30), "Leather", 0.012); p.box((3.3, 0.545, 0.28), (0.36, 0.035, 0.30), "Rag", 0.012, 7)
    # drawers and a second board of jigs towards the door
    drawers(p, -5.9, -5.1, 0.50, 0.06, 0.98, [1, 1, 1.4, 1.6, 1.9], "Iron", "Sage")
    drawers(p, -5.08, -4.28, 0.50, 0.06, 0.98, [1, 1, 1.4, 1.6, 1.9], "Iron", "Sage")
    p.box((-5.09, 1.0, 0.27), (1.70, 0.045, 0.56), "Oak", 0.008)
    p.box((-5.45, 1.13, 0.24), (0.46, 0.21, 0.24), "Red", 0.012)
    p.box((-5.45, 1.245, 0.24), (0.22, 0.02, 0.025), "Chrome", 0.006)
    for i in range(5):
        can(p, (-4.98 + i * 0.13, 1.022, 0.20), 0.05, 0.16 + 0.03 * (i % 3), ("Sage", "Red", "Iron", "Amber", "Navy")[i])
    for u in (-5.45, -4.72):
        swan(p, u, 2.30); bulb(lamps, u, 2.30)
    # aprons on hooks
    for i, mat in enumerate(("Navy", "Leather")):
        x = 5.35 + i * 0.42
        p.rod((x, 1.86, 0), (x, 1.88, 0.08), 0.007, "Brass", 8)
        p.plate([(-0.20, 0.0), (0.20, 0.0), (0.18, 0.50), (0.09, 0.62), (0.07, 0.80), (0.0, 0.86), (-0.07, 0.80), (-0.09, 0.62), (-0.18, 0.50)], (x, 1.0, 0.03), (1, 0, 0), (0, 1, 0), 0.03, mat)


def overhead(roof, tubes, glow):
    """Oak beams and joists under the boards, two slim lamps over the car, a string of bulbs."""
    roof.quad((-W, H, -L), (W, H, -L), (W, H, L), (-W, H, L), "Boards")
    beams = (-4.75, -1.6, 1.6, 4.75)
    for z in beams:
        roof.box((0, H - 0.29, z), (2 * W, 0.24, 0.17), "Beam", 0.012)
        for s in (-1, 1):
            roof.box((s * (W - 0.05), H - 0.29, z), (0.02, 0.30, 0.22), "Iron", 0.003)
    for k in range(17):
        x = -W + 0.30 + k * (2 * W - 0.6) / 16
        roof.box((x, H - 0.085, 0), (0.065, 0.17, 2 * L), "Beam", 0.004)
    y = 2.92
    for x in (-1.32, 1.32):
        tubes.quad((x - 0.035, y, -2.35), (x + 0.035, y, -2.35), (x + 0.035, y, 2.35), (x - 0.035, y, 2.35), "Tube")
        roof.box((x, y + 0.036, 0), (0.10, 0.066, 4.78), "Iron", 0.005)
        for z in (-1.6, 1.6):
            roof.rod((x, y + 0.06, z), (x, H - 0.40, z), 0.005, "Steel", 6)
    roof.tube([(-W + 0.12, H - 0.08, -L), (-W + 0.12, H - 0.08, L)], 0.028, "Steel", 12)
    # guinguette: between the beams, on the side of the bench and across the back
    def garland(a, b, sag, n):
        a, b = Vector(a), Vector(b)
        path = [a.lerp(b, t) - Vector((0, sag * 4 * t * (1 - t), 0)) for t in (k / 24 for k in range(25))]
        roof.tube(path, 0.0045, "Black", 5)
        for k in range(n):
            t = (k + 0.5) / n
            q = a.lerp(b, t) - Vector((0, sag * 4 * t * (1 - t), 0))
            roof.rod(q, q - Vector((0, 0.045, 0)), 0.013, "Black", 8)
            glow.lathe(q - Vector((0, 0.045, 0)), (0, -1, 0), [(0.012, 0), (0.024, 0.02), (0.028, 0.038), (0.02, 0.058), (0, 0.066)], "Bulb", 10)
    low = H - 0.42
    garland((-3.9, low, -4.75), (-2.7, low, -1.6), 0.20, 9)
    garland((-1.6, low, -4.75), (-3.9, low, -4.75), 0.16, 6)
    garland((-1.6, low, -4.75), (2.6, low, -4.75), 0.26, 10)
    garland((-2.7, low, 1.6), (-3.9, low, 4.75), 0.20, 9)
    garland((-3.9, low, 4.75), (0.0, low, 4.75), 0.24, 9)
    garland((0.0, low, 4.75), (3.9, low, 4.75), 0.24, 9)
    garland((3.9, low, 4.75), (3.9, low, 1.6), 0.20, 8)


# where each wall stands: its elevation is turned, then pushed back
SIDES = dict(NX=((-W, 0, 0), 90), PX=((W, 0, 0), -90), NZ=((0, 0, -L), 0), PZ=((0, 0, L), 180))
# the lens can see a side only from this box: beyond, the side has stepped aside
SEEN = dict(NX=((-4.4, 12), (0, 11), (-12, 12)), PX=((-12, 4.4), (0, 11), (-12, 12)), NZ=((-12, 12), (0, 11), (-6.2, 12)), PZ=((-12, 12), (0, 11), (-12, 6.2)))


def shell():
    """Outer skin, for the light only: the sky enters by the glass and never by the joints."""
    p, far, deep = Part("Shell"), 0.13, 0.05
    band = (DOOR[0], DOOR[1], 0.015 + (DOOR[3] - 0.02) * 0.6, 0.015 + (DOOR[3] - 0.02) * 0.8)
    openings(p, [band, *WINDOWS])
    a, b, c, d = band
    for y in (c, d):
        p.quad((a, y, 0), (b, y, 0), (b, y, far - 0.05), (a, y, far - 0.05), "Black")
    p.move(0, (0, 0, -L - far), 0)
    x, z, top = W + deep, L + far, H + deep
    for s in (-x, x):
        p.quad((s, -deep, -z), (s, -deep, z), (s, top, z), (s, top, -z), "Black")
    for y in (-deep, top):
        p.quad((-x, y, -z), (x, y, -z), (x, y, z), (-x, y, z), "Black")
    p.quad((-x, -deep, L + deep), (x, -deep, L + deep), (x, top, L + deep), (-x, top, L + deep), "Black")
    # around the facade: the holes stop at the walls of the room
    for lo, hi in (((-x, -deep), (-W, top)), ((W, -deep), (x, top)), ((-W, -deep), (W, 0)), ((-W, H), (W, top))):
        p.quad((*lo, -z), (hi[0], lo[1], -z), (*hi, -z), (lo[0], hi[1], -z), "Black")
    return p


def build_set():
    parts = {}
    def part(name):
        return parts.setdefault(name, Part(name))
    walls = {k: part("Walls_" + k) for k in SIDES}
    props = {k: part("Props_" + k) for k in SIDES}
    lamps = {k: part("Tubes_Task" + k) for k in ("NX", "PX", "NZ", "PZ")}
    neon, tubes, glow, roof = part("Tubes_Neon"), part("Tubes_Lines"), part("Tubes_Bulbs"), part("Ceiling")

    for k, half in (("NX", L), ("PX", L), ("PZ", W)):
        walls[k].quad((-half, 0, 0), (half, 0, 0), (half, H, 0), (-half, H, 0), "Wall")
    openings(walls["NZ"], [DOOR, *WINDOWS])
    bench_wall(props["NX"], lamps["NX"], neon)
    door_wall(props["NZ"], lamps["NZ"])
    plan_wall(props["PZ"], lamps["PZ"])
    lounge_wall(props["PX"], lamps["PX"])
    for k, half in (("NX", L), ("PX", L), ("PZ", W)):
        props[k].box((0, 0.055, 0.010), (2 * half, 0.11, 0.020), "Sage", 0.004)
    for a, b in ((-W, DOOR[0] - 0.09), (DOOR[1] + 0.09, W)):
        props["NZ"].box(((a + b) / 2, 0.055, 0.010), (b - a, 0.11, 0.020), "Sage", 0.004)
    for k, (to, turn) in SIDES.items():
        for p in (walls[k], props[k], lamps.get(k)):
            if p:
                p.move(0, to, turn)
    neon.move(0, *SIDES["NX"])
    overhead(roof, tubes, glow)
    for k in SIDES:
        props[k].cull(SEEN[k])
    roof.cull(((-12, 12), (0, 2.9), (-12, 12)))

    panes = part("Panes")
    glass = [(*w, -0.115) for w in WINDOWS] + [(DOOR[0], DOOR[1], 0.015 + (DOOR[3] - 0.02) * 0.6, 0.015 + (DOOR[3] - 0.02) * 0.8, -0.02)]
    for a, b, c, d, z in glass:
        panes.quad((a, c, z - L), (b, c, z - L), (b, d, z - L), (a, d, z - L), "Panes")
    return parts
