"""Fair the painted panels and rebuild every shut line. Replayable on the original scenes.

blender -b --factory-startup -P Art/refine_body.py -- [light] [usdz] [save] [tidy] [copy]
Run it once, on the original scenes. 'light' thins the heavy parts of Art/Golf.usdz and drops its old steering
wheels, 'usdz' replaces the painted panels in it, 'save' updates Atelier and Habitacle. On finished scenes, 'tidy' only
cleans the panels and 'copy' gives those of Atelier to Controle-3p. BODY_USDZ names another file.
World frame: metres, +X driver, -Y front, +Z up.
"""

import os, sys, re, math, time
import bpy, bmesh
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree
from mathutils.kdtree import KDTree

args = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
ART = os.path.dirname(os.path.abspath(__file__))

ROLL = 0.0017  # radius of the folded edge
FOLD = 0.75  # radians, sharper edges bound the skin
DEPTH = 0.009  # height of the dark flange behind it
CELL = 0.036  # longest edge on the skin, shorter where it curves
SEAL = "ApertureEPDM"

BONNET, WINGL, WINGR = "Bonnet.017_Paint2_0", "FrontWing.012_Paint2_0_Left", "FrontWing.012_Paint2_0_Right"
ROOF, HATCH = "QuarterAndRoof.011_Paint2_0", "Tailgate_OuterSkin"
FRONT, APRON, REAR, REARAPRON = "Street_BumperUpper", "Street_Apron", "Street_RearUpper", "Street_RearApron"
SPORTF, SPORTR = "Sport_BumperFront_Cut.034_Paint2_0", "Sport_BumperBack.012_Paint2_0"


# The donor rolls these edges softly. Cut further back and fold with a wider radius.
SOFT = {FRONT: 0.0045, REAR: 0.0045, HATCH: 0.0035, SPORTF: 0.0045, SPORTR: 0.0045}


def doors(style):
    return [style + "_Doors.011_Paint2_0_" + s for s in ("Left", "Right")]


REARDOORS = ["Five_DoorRear_L", "Five_DoorRear_R"]
HEADERS = ["Five_JambFront_L_Header", "Five_JambFront_R_Header"]

# Each set is faired together, only the listed 'edit' panels are written.
COMMON = [BONNET, WINGL, WINGR, HATCH, FRONT, APRON, REAR, REARAPRON]
SETS = [
    dict(all=COMMON + ["Five_" + ROOF] + doors("Five") + REARDOORS + HEADERS, edit=None, bowls=[(0.200, 0.801), (0.981, 0.831)]),
    dict(all=[BONNET, WINGL, WINGR, HATCH, REAR, "Three_" + ROOF] + doors("Three"), edit=["Three_" + ROOF] + doors("Three"), bowls=[(0.323, 0.804)]),
    dict(all=[BONNET, WINGL, WINGR, HATCH, SPORTF, SPORTR, "Five_" + ROOF], edit=[SPORTF, SPORTR], bowls=[]),
]

PANELS = sorted({n for s in SETS for n in s["edit"] or s["all"]})

# (first panel, second panel, gap in mm). The first one carries the seal that closes the slot.
SHUTS = []
for i, wing in enumerate((WINGL, WINGR)):
    SHUTS += [(wing, BONNET, 3.6), (wing, FRONT, 2.4), (wing, SPORTF, 2.4), ("Five_" + ROOF, wing, 2.4), ("Three_" + ROOF, wing, 2.4)]
    for style in ("Five", "Three"):
        SHUTS += [(wing, doors(style)[i], 3.8), (style + "_" + ROOF, doors(style)[i], 3.8)]
    SHUTS += [
        (REARDOORS[i], doors("Five")[i], 3.8),
        ("Five_" + ROOF, REARDOORS[i], 3.8),
        (HEADERS[i], doors("Five")[i], 3.8),
    ]
for style in ("Five", "Three"):
    SHUTS += [(style + "_" + ROOF, HATCH, 4.2), (style + "_" + ROOF, REAR, 2.4), (style + "_" + ROOF, SPORTR, 2.4)]
SHUTS += [(REAR, HATCH, 8.0)]
# Donors with more triangles than their shape needs.
DENSE = {HATCH: 0.45, "Five_" + ROOF: 0.4, "Three_" + ROOF: 0.4}
# Edges of one pressing that the donor split in two.
JOINS = [(FRONT, APRON), (REAR, REARAPRON), (HEADERS[0], "Five_" + ROOF), (HEADERS[1], "Five_" + ROOF)]


def say(*words):
    print("%4.0f s" % (time.time() - CLOCK), *words, flush=True)


CLOCK = time.time()


def ramp(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def unit(a):
    return a / np.maximum(np.linalg.norm(a, axis=-1, keepdims=True), 1e-12)


class Panel:
    def __init__(self, name, bm):
        self.name, self.bm = name, bm
        self.skin = bm.faces.layers.int.new("skin")
        self.normal = bm.verts.layers.float_vector.new("fair")
        self.roll = bm.faces.layers.int.new("roll")

    def faces(self):
        return [f for f in self.bm.faces if f[self.skin]]

    def rim(self):
        return [e for e in self.bm.edges if sum(1 for f in e.link_faces if f[self.skin] == 1) == 1]


def load(names):
    dg = bpy.context.evaluated_depsgraph_get()
    result = {}
    for n in names:
        o = bpy.data.objects[n]
        bm = bmesh.new()
        bm.from_mesh(o.evaluated_get(dg).to_mesh())
        bm.transform(o.matrix_world)
        bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=3e-5)
        bmesh.ops.dissolve_degenerate(bm, edges=bm.edges[:], dist=3e-5)
        bmesh.ops.triangulate(bm, faces=bm.faces[:])
        bm.normal_update()
        if n != HATCH:
            clean(bm)
        shape = None
        if n in DENSE:
            shape = BVHTree.FromBMesh(bm), [[np.array(v.normal) for v in f.verts] for f in bm.faces], [[np.array(v.co) for v in f.verts] for f in bm.faces]
            bm = collapse(bm, DENSE[n])
        result[n] = Panel(n, bm)
        result[n].shape = shape
    return result


def even_faces(panel, near=None):
    """Turn the edges of the smooth skin so that its triangles are as regular as possible."""
    bm = panel.bm
    clean(bm, (0.0002, 0.0002))
    faces = [f for f in bm.faces if f[panel.skin] == 1]
    if near:
        faces = [f for f, d in zip(faces, near(np.array([f.calc_center_median() for f in faces]))) if d < 0.02]
    chosen = set(faces)
    edges, line = [], {v for e in bm.edges if e.calc_face_angle(0) > 0.10 for v in e.verts}
    for e in bm.edges:  # never next to a style line
        if len(e.link_faces) == 2 and all(f in chosen for f in e.link_faces) and not any(v in line for f in e.link_faces for v in f.verts) and all(f[panel.skin] == 1 for f in e.link_faces) and e.calc_face_angle(3) < 0.12:
            n = [v[panel.normal].normalized() for v in {v for f in e.link_faces for v in f.verts}]
            slim = min(f.calc_area() for f in e.link_faces) < 0.03 * e.calc_length() ** 2
            if min(a.dot(b) for a in n for b in n) > (0.997 if slim else 0.9985):
                edges.append(e)
    bmesh.ops.beautify_fill(bm, faces=faces, edges=edges, use_restrict_tag=False, method="ANGLE")
    bm.normal_update()


def clean(bm, sizes=(0.0003, 0.0007, 0.0007)):
    """Remove the crumbs, folded slivers and loose fins the donor booleans left behind."""
    for size in sizes:
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=size)
        bmesh.ops.dissolve_degenerate(bm, dist=size, edges=bm.edges)
        bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 3])
        seen, extra = set(), []
        for f in bm.faces:
            key = frozenset(f.verts)
            extra += [f] if key in seen else []
            seen.add(key)
        bmesh.ops.delete(bm, geom=extra, context="FACES")
        for _ in range(4):
            fins = set()
            for e in bm.edges:
                if len(e.link_faces) > 2:
                    f = min(e.link_faces, key=lambda f: f.calc_area())
                    long = max(e.calc_length() for e in f.edges)
                    if f.calc_area() < 6e-6 or f.calc_area() / long ** 2 < 0.03 or any(o.is_boundary for o in f.edges) and f.calc_area() < 4e-5:
                        fins.add(f)
            if not fins:
                break
            bmesh.ops.delete(bm, geom=list(fins), context="FACES")
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    bm.normal_update()


def collapse(bm, keep):
    me = bpy.data.meshes.new("thin")
    bm.to_mesh(me)
    obj = bpy.data.objects.new("thin", me)
    bpy.context.scene.collection.objects.link(obj)
    m = obj.modifiers.new("Light", "DECIMATE")
    m.ratio, m.use_collapse_triangulate = keep, True
    bpy.context.view_layer.update()
    out = bmesh.new()
    out.from_mesh(obj.evaluated_get(bpy.context.evaluated_depsgraph_get()).to_mesh())
    bpy.data.objects.remove(obj)
    out.normal_update()
    return out


def recall(panel):
    """Vertex normals of the dense donor, read on the lighter panel."""
    tree, normals, points = panel.shape
    for v in panel.bm.verts:
        at, _, f, _ = tree.find_nearest(v.co)
        a, b, c = points[f]
        area = np.cross(b - a, c - a)
        whole = max(area @ area, 1e-30)
        s, t = np.cross(np.array(at) - a, c - a) @ area / whole, np.cross(b - a, np.array(at) - a) @ area / whole
        n = normals[f][0] * (1 - s - t) + normals[f][1] * s + normals[f][2] * t
        v[panel.normal] = Vector(n).normalized()


def find_skin(panels):
    """The visible sheet: faces that see the sky along their normal, grown over smooth edges."""
    points, tris = [], []
    for p in panels.values():
        base = len(points)
        p.bm.verts.index_update()
        points += [v.co.copy() for v in p.bm.verts]
        tris += [[base + v.index for v in f.verts] for f in p.bm.faces]
    tree = BVHTree.FromPolygons(points, tris)
    for p in panels.values():
        seen = set()
        for f in p.bm.faces:
            n = f.normal
            if n.length > 0.5 and tree.ray_cast(f.calc_center_median() + n * 2e-4, n, 3)[0] is None:
                seen.add(f)
        # Sheets are bounded by the crisp fold. A sheet is skin when most of it is seen.
        left, parts = set(p.bm.faces), []
        while left:
            stack, part = [left.pop()], []
            while stack:
                f = stack.pop()
                part.append(f)
                for e in f.edges:
                    if len(e.link_faces) == 2 and e.calc_face_angle(0) < FOLD:
                        for g in e.link_faces:
                            if g in left:
                                left.discard(g)
                                stack.append(g)
            area = sum(f.calc_area() for f in part)
            parts.append((area, sum(f.calc_area() for f in part if f in seen) / max(area, 1e-9), part))
        whole = max(a for a, _, _ in parts)
        for area, share, part in parts:
            if share < 0.5 or area < whole * 0.4:
                continue
            inside, top = set(part), {f for f in part if f in seen}
            for _ in range(4):
                for f in part:
                    near = [g for e in f.edges for g in e.link_faces if g is not f and g in inside]
                    k = sum(g in top for g in near) / max(1, len(near))
                    if k > 0.51:
                        top.add(f)
                    elif k < 0.49:
                        top.discard(f)
            # 1 is the outer sheet, 2 its softly folded return.
            for f in part:
                f[p.skin] = 1 if f in top or share > 0.985 else 2


def refine(panel, size, near=None, short=0.009):
    """Split long skin edges. The new points sit on the donor facets, the fairing then rounds them."""
    bm = panel.bm
    for _ in range(6):
        todo = [e for e in bm.edges if e.calc_length() > size and any(f[panel.skin] for f in e.link_faces)]
        if near and todo:
            close = near(coords([v for e in todo for v in e.verts])).reshape(-1, 2).min(1)
            todo = [e for e, d in zip(todo, close) if d < 0.007]
        if not near:
            for e in bm.edges:
                long = e.calc_length()
                if long <= size and long > 0.004 and e.link_faces and all(f[panel.skin] for f in e.link_faces):
                    a, b = e.verts
                    bend = a[panel.normal].dot(b[panel.normal])
                    # The hollow above the sill mirrors the ceiling lamps, it needs closer rows.
                    hollow = "Door" in panel.name and abs(a.co.x) > 0.7 and 0.27 < a.co.z < 0.42 and -0.8 < a.co.y < 0.95
                    if bend < 0.976 and long > short or hollow and bend < 0.996:
                        todo.append(e)
        if not todo:
            break
        bmesh.ops.subdivide_edges(bm, edges=todo, cuts=1)
        bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 3])
        for v in bm.verts:
            if v[panel.normal].length < 0.999:
                v[panel.normal] = v[panel.normal].normalized()


def samples(panels, step=0.007):
    rng = np.random.default_rng(4)
    points, normals = [], []
    for p in panels.values():
        for f in p.faces():
            a, b, c = (np.array(v.co) for v in f.verts)
            count = f.calc_area() / step**2
            k = int(count) + (rng.random() < count % 1)
            if k:
                u, v = rng.random((2, k))
                flip = u + v > 1
                u[flip], v[flip] = 1 - u[flip], 1 - v[flip]
                points.append(a + u[:, None] * (b - a) + v[:, None] * (c - a))
                normals.append(np.repeat([np.array(f.normal)], k, 0))
    return np.concatenate(points), np.concatenate(normals)


def fields(x, bowls):
    """(stretch along the car, strength) at each point."""
    side = ramp(0.60, 0.70, np.abs(x[:, 0]))
    ring = np.minimum(np.hypot(x[:, 1] + 1.2135, x[:, 2] - 0.31), np.hypot(x[:, 1] - 1.2975, x[:, 2] - 0.31))
    ends = ramp(-1.72, -1.55, x[:, 1]) * ramp(1.62, 1.45, x[:, 1])
    stretch = side * ramp(0.47, 0.60, ring) * ends * ramp(0.95, 0.85, x[:, 2])
    strength = np.ones(len(x))
    for y, z in bowls:  # the bowls behind the door handles stay as pressed
        strength *= 1 - side * ramp(0.066, 0.058, np.hypot(x[:, 1] - y, 1.3 * (x[:, 2] - z)))
    return stretch, strength


def neighbours(q, p, reach):
    """Ragged pairs (query, point) closer than reach. Points are binned on a grid of that size."""
    low = np.minimum(q.min(0), p.min(0)) - reach
    size = np.ceil((np.maximum(q.max(0), p.max(0)) - low) / reach).astype(np.int64) + 2
    code = lambda c: (c[:, 0] * size[1] + c[:, 1]) * size[2] + c[:, 2]
    cell = np.floor((p - low) / reach).astype(np.int64)
    key = code(cell)
    order = np.argsort(key)
    key = key[order]
    home = np.floor((q - low) / reach).astype(np.int64)
    left, right = [], []
    for step in np.ndindex(3, 3, 3):
        k = code(home + np.array(step) - 1)
        a, b = np.searchsorted(key, k, "left"), np.searchsorted(key, k, "right")
        n = b - a
        if not n.sum():
            continue
        i = np.repeat(np.arange(len(q)), n)
        j = order[np.arange(n.sum()) - np.repeat(np.cumsum(n) - n, n) + np.repeat(a, n)]
        keep = ((q[i] - p[j]) ** 2).sum(1) < reach * reach
        left.append(i[keep])
        right.append(j[keep])
    return np.concatenate(left), np.concatenate(right)


def fit(x, n, sp, sn, sigma, stretch, agree=(0.80, 0.94)):
    """Moving least squares, one quadratic patch per point. Returns the projected point, its normal, the support."""
    scale = np.array([1, 1 / stretch, 1])
    out, nout, ok = x.copy(), n.copy(), np.zeros(len(x), bool)
    pairs = [(i, j) for i in range(6) for j in range(i, 6)]
    order = np.argsort(x[:, 1])
    for sel in np.array_split(order, max(1, len(x) // 6000)):
        i, j = neighbours(x[sel] * scale, sp * scale, 2.4 * sigma)
        rel = sp[j] - x[sel][i]
        near = np.exp(-0.5 * ((rel * scale) ** 2).sum(1) / sigma**2)
        axis = n[sel]
        for _ in range(2):
            helper = np.where(np.abs(axis[:, 1:2]) < 0.8, [[0, 1, 0]], [[1, 0, 0]])
            a = unit(np.cross(helper, axis))
            b = np.cross(axis, a)
            u, v, w = ((rel * q[i]).sum(1) for q in (a / sigma, b / sigma, axis))
            weight = near * ramp(*agree, (sn[j] * axis[i]).sum(1))
            q = [np.ones_like(u), u, v, u * u, u * v, v * v]
            add = lambda t: np.bincount(i, t, len(sel))
            m = np.empty((len(sel), 6, 6))
            for r, c in pairs:
                m[:, r, c] = m[:, c, r] = add(q[r] * q[c] * weight)
            total = m[:, 0, 0].copy()
            m += np.eye(6) * (1e-4 * total[:, None, None] + 1e-9) * np.array([0.001, 0.01, 0.01, 1, 1, 1])
            c = np.linalg.solve(m, np.stack([add(t * w * weight) for t in q], 1)[..., None])[..., 0]
            foot = x[sel] + axis * c[:, :1]
            axis = unit(axis - a * c[:, 1:2] / sigma - b * c[:, 2:3] / sigma)
        out[sel], nout[sel], ok[sel] = foot, axis, total > 8
    return out, nout, ok


def steady(x, n):
    """Normals that change evenly across the points: a straight reflection needs it more than an exact one."""
    scale, out = np.array([1, 1 / 8, 1]) / 0.012, n.copy()
    order = np.argsort(x[:, 1])
    for sel in np.array_split(order, max(1, len(x) // 3000)):
        i, j = neighbours(x[sel] * scale, x * scale, 2.4)
        rel = (x[j] - x[sel][i]) * scale
        weight = np.exp(-0.5 * (rel**2).sum(1)) * ramp(0.88, 0.95, (n[j] * n[sel][i]).sum(1))
        base = np.stack([np.ones(len(rel)), rel[:, 1], rel[:, 2]], 1)
        m, v = np.empty((len(sel), 3, 3)), np.empty((len(sel), 3, 3))
        for a in range(3):
            for b in range(3):
                m[:, a, b] = np.bincount(i, base[:, a] * base[:, b] * weight, len(sel))
                v[:, a, b] = np.bincount(i, base[:, a] * n[j, b] * weight, len(sel))
        m += np.eye(3) * 1e-3 * m[:, :1, :1]
        out[sel] = unit(np.linalg.solve(m, v)[:, 0])
    return out


def fair(panels, edit, bowls, source):
    (sp, sn), (dense, densen) = source
    say("samples", len(sp))
    keep = fields(sp, bowls)[1] > 0.5
    sp, sn = sp[keep], sn[keep]
    points, owners = [], []
    for p in panels.values():
        if p.name in edit and p.name != HATCH:  # the hatch is already dense and clean
            for v in p.bm.verts:
                faces = [f for f in v.link_faces if f[p.skin]]
                if faces:
                    n = sum((f.normal * f.calc_area() for f in faces), Vector())
                    points.append((*v.co, *n.normalized()))
                    owners.append((v, p))
    data = np.array(points)
    x, n = data[:, :3], unit(data[:, 3:])
    stretch, strength = fields(x, bowls)
    a, na, ok = fit(x, n, sp, sn, 0.013, 1)
    say('points', len(x))
    long = stretch > 0.001
    b, nb = a.copy(), na.copy()
    b[long], nb[long], okb = fit(x[long], n[long], sp[::3], sn[::3], 0.014, 5)
    y = a + (b - a) * stretch[:, None]
    ny = unit(na + (nb - na) * stretch[:, None])
    # Tight creases need a shorter reach. Spread the choice so that neighbours agree.
    index = {v: i for i, (v, _) in enumerate(owners)}
    edges = np.array([(index[e.verts[0]], index[e.verts[1]]) for p in panels.values() for e in p.bm.edges
                      if e.verts[0] in index and e.verts[1] in index])
    tight = ramp(0.0004, 0.0012, np.linalg.norm(y - x, axis=1))
    tight = np.where(ok, tight, 1)
    for turn in range(6):
        total, count = np.zeros(len(x)), np.zeros(len(x))
        for i, j in ((0, 1), (1, 0)):
            if turn < 2:
                np.maximum.at(total, edges[:, i], tight[edges[:, j]])
            else:
                np.add.at(total, edges[:, i], tight[edges[:, j]])
                np.add.at(count, edges[:, i], 1)
        tight = np.maximum(tight, total) if turn < 2 else (tight + total) / (1 + count)
    hard = tight > 0.001
    c, nc, okc = fit(x[hard], n[hard], dense, densen, 0.0045, 1, (0.1, 0.4))
    along = stretch[hard] > 0.001  # the style lines of the flanks run along the car
    d, nd, okd = fit(x[hard][along], n[hard][along], dense, densen, 0.005, 9, (0.1, 0.4))
    s = (stretch[hard][along] * okd)[:, None]
    c[along] += (d - c[along]) * s
    nc[along] = unit(nc[along] + (nd - nc[along]) * s)
    drift = np.linalg.norm(c - x[hard], axis=1)
    bad = ~okc | (drift > 0.0018)
    c[bad], nc[bad] = x[hard][bad], n[hard][bad]
    t = tight[hard][:, None]
    y[hard] += (c - y[hard]) * t
    ny[hard] = unit(ny[hard] + (nc - ny[hard]) * t)
    say("tight", int(hard.sum()), "kept", int(bad.sum()))
    # The hollow above the sill mirrors the ceiling lamps. One long patch keeps the reflection straight.
    height = ramp(0.275, 0.29, x[:, 2]) * ramp(0.43, 0.40, x[:, 2]) * stretch
    low = height > 0.001
    d, nd, okd = fit(x[low], n[low], dense, densen, 0.005, 14, (0.3, 0.6))
    good = okd & (np.linalg.norm(d - x[low], axis=1) < 0.004)
    say("hollow", int(low.sum()), "kept", int((~good).sum()))
    h = (height[low] * good)[:, None]
    y[low] += (d - y[low]) * h
    ny[low] = unit(ny[low] + (nd - ny[low]) * h)
    ny[low] = unit(ny[low] + (steady(y[low], ny[low]) - ny[low]) * h)
    move = (y - x) * strength[:, None]
    size = np.linalg.norm(move, axis=1)
    say("moved mm p50 %.2f p95 %.2f max %.2f" % tuple(1000 * np.percentile(size, [50, 95, 100])))
    x2, n2 = x + move, unit(n + (ny - n) * strength[:, None])
    for (v, p), q, m in zip(owners, x2, n2):
        v.co = q
        v[p.normal] = m
    for p in panels.values():
        p.bm.normal_update()


def chains(edges):
    """Ordered vertex runs along the rim."""
    links = {}
    for e in edges:
        for v in e.verts:
            links.setdefault(v, []).append(e)
    left = set(edges)
    runs = []
    starts = [v for v, l in links.items() if len(l) != 2] + list(links)
    for v in starts:
        while True:
            e = next((e for e in links[v] if e in left), None)
            if e is None:
                break
            run = [v]
            u = v
            while e:
                left.discard(e)
                u = e.other_vert(u)
                run.append(u)
                e = next((k for k in links[u] if k in left), None) if len(links[u]) == 2 else None
            runs.append(run)
    return runs


def resample(line, step):
    s = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(line[:, :3], axis=0), axis=1))])
    keep = np.concatenate([[True], np.diff(s) > 1e-7])
    k = max(2, int(round(s[-1] / step)) + 1)
    t = np.linspace(0, s[-1], k)
    return np.stack([np.interp(t, s[keep], line[keep, i]) for i in range(line.shape[1])], 1)


def even(line, step, half, order=2):
    """Local quadratic regression along the line, robust at both ends."""
    out = line.copy()
    k = int(half / step)
    for i in range(len(line)):
        a, b = max(0, i - k), min(len(line), i + k + 1)
        if b - a < 5:
            continue
        t = (np.arange(a, b) - i) / k
        w = (1 - np.abs(t) ** 3 * 0.98) ** 2
        q = np.stack([t**j for j in range(order + 1)], 1)
        out[i] = np.linalg.lstsq(q * w[:, None], line[a:b] * w[:, None], rcond=None)[0][0]
    return out


class Seam:
    """Centre line of a slot, with a frame: tangent, sheet normal, lateral axis."""

    def __init__(self, line, normals, gap, extend=0.012):
        step = 0.002
        both = resample(np.hstack([line, normals]), step)
        both = even(both, step, 0.030)
        c, n = both[:, :3], both[:, 3:]
        if extend:
            k = int(extend / step)
            head = unit(c[0] - c[4])
            tail = unit(c[-1] - c[-5])
            grow = np.arange(1, k + 1)[:, None] * step
            c = np.concatenate([(c[0] + head * grow)[::-1], c, c[-1] + tail * grow])
            n = np.concatenate([np.repeat(n[:1], k, 0), n, np.repeat(n[-1:], k, 0)])
        self.c, self.gap = c, gap
        self.tail = int(extend / step)
        self.t = unit(np.gradient(c, axis=0))
        self.n = unit(n - self.t * (n * self.t).sum(1, keepdims=True))
        self.b = np.cross(self.n, self.t)
        self.tree = KDTree(len(c))
        for i, p in enumerate(c):
            self.tree.insert(p, i)
        self.tree.balance()

    def locate(self, points, reach=0.045):
        """Lateral distance, height above the sheet and station of each point."""
        points = np.atleast_2d(np.asarray(points, float))
        lateral, height, station = np.ones(len(points)), np.zeros(len(points)), np.zeros(len(points), int)
        box = np.all((points > self.c.min(0) - reach) & (points < self.c.max(0) + reach), 1)
        for part in np.array_split(np.nonzero(box)[0], 1 + box.sum() // 4000):
            if not len(part):
                continue
            p = points[part]
            far = (p**2).sum(1)[:, None] + (self.c**2).sum(1)[None] - 2 * p @ self.c.T
            i = far.argmin(1)
            r = p - self.c[i]
            along, side = (r * self.t[i]).sum(1), (r * self.b[i]).sum(1)
            past = ((i == 0) | (i == len(self.c) - 1)) & (np.abs(along) > 0.0011)
            side = np.where(past, np.hypot(side, along), np.abs(side))
            close = far[np.arange(len(p)), i] < reach**2
            lateral[part] = np.where(close, side, 1.0)
            height[part] = np.where(close, (r * self.n[i]).sum(1), 0)
            station[part] = i
        return lateral, height, station


def coords(items):
    return np.array([v.co for v in items]).reshape(-1, 3)


def rim_points(panel):
    runs = []
    for run in chains(panel.rim()):
        line = np.array([(*v.co, *v[panel.normal]) for v in run])
        length = np.linalg.norm(np.diff(line[:, :3], axis=0), axis=1).sum()
        if length > 0.03:
            runs.append(resample(line, 0.003))
    return runs


def seam(a, b, gap, reach=0.011, extend=0.012):
    """Middle of the slot between two rims, following the first one."""
    pts = np.concatenate(rim_points(b))
    tree = KDTree(len(pts))
    for i, p in enumerate(pts):
        tree.insert(p[:3], i)
    tree.balance()
    found = []
    for run in rim_points(a):
        closed = np.linalg.norm(run[0, :3] - run[-1, :3]) < 0.006
        hits = [tree.find(p[:3]) for p in run]
        good = np.array([h[2] < reach for h in hits])
        mid = np.array([np.concatenate([(p[:3] + pts[h[1], :3]) / 2, unit(p[3:] + pts[h[1], 3:])]) for p, h in zip(run, hits)])
        if closed and good.any() and not good.all():
            k = int(np.argmin(good))
            good, mid = np.roll(good, -k), np.roll(mid, -k, 0)
        i = 0
        while i < len(good):
            if not good[i]:
                i += 1
                continue
            j = last = i
            while j < len(good) and j - last < 12:
                if good[j]:
                    last = j
                j += 1
            part = mid[i : last + 1][good[i : last + 1]]
            if len(part) > 14:
                found.append(part)
            i = last + 1
    found.sort(key=len, reverse=True)
    result = []
    for part in found:
        if len(part) < len(found[0]) * 0.25:
            continue
        # The same slot can be met twice, on the outer edge and on a return.
        if any(np.median([s.tree.find(p[:3])[2] for p in part]) < 0.012 for s in result):
            continue
        result.append(Seam(part[:, :3], part[:, 3:], gap, extend))
    return result


def snap(panel, away):
    """Slide the skin points next to the cut line onto it, so that the cut leaves no slivers."""
    skin = [v for v in panel.bm.verts if any(f[panel.skin] == 1 for f in v.link_faces) and not v.is_boundary]
    was = away(coords(skin))
    near = {}
    for v, d in zip(skin, was):
        reach = 0.42 * min((e.other_vert(v).co - v.co).length for e in v.link_edges)
        if abs(d) < min(0.0035, max(reach, 0.0008)):
            near[v] = abs(d)
    for f in {f for v in near for f in v.link_faces}:  # a triangle keeps one point off the line
        if all(v in near for v in f.verts):
            del near[max(f.verts, key=near.get)]
    points = list(near)
    if not points:
        return
    x = coords(points)
    n = np.array([v[panel.normal].normalized() for v in points])
    u = np.cross(n, np.where(np.abs(n[:, :1]) < 0.7, [[1.0, 0, 0]], [[0, 1.0, 0]]))
    u /= np.linalg.norm(u, axis=1)[:, None]
    w = np.cross(n, u)
    for _ in range(4):
        d, step = away(x), 2e-4
        g = u * ((away(x + u * step) - d) / step)[:, None] + w * ((away(x + w * step) - d) / step)[:, None]
        move = g * (d / np.maximum((g * g).sum(1), 0.25))[:, None]
        x -= move
    for v, p in zip(points, x):
        if (Vector(p) - v.co).length < 0.005:
            v.co = p


def slot(panel, seams):
    """Cut the slots out of the panel and fold a rounded edge down on each side."""
    bm = panel.bm
    near = lambda p: np.min([s.locate(p)[0] for s, _ in seams], 0)
    refine(panel, 0.014, near)
    if panel.name != HATCH:
        even_faces(panel, near)
    layers = [bm.verts.layers.float.new(k) for k in ("ox", "oy", "oz")]  # before any lookup by vertex
    soft = SOFT.get(panel.name, 0)
    roll = soft or ROLL

    def away(where):
        """Distance to the cut line, negative inside the slot."""
        values = []
        for s, _ in seams:
            d, h, _ = s.locate(where)
            values.append(np.where((h > -0.022) & (h < 0.008), d - s.gap / 2 - roll, 0.03))
        values = np.sort(np.minimum(values, 0.03), 0)
        field = values[0]
        if len(values) > 1:  # round the corner where two slots meet
            k = 0.006
            field = field - (np.maximum(0, k - (values[1] - values[0])) / k) ** 2 * k / 4
        return field

    snap(panel, away)
    field = away(coords(bm.verts))
    field[np.abs(field) < 2e-5] = 0
    dist = dict(zip(bm.verts, field))
    crossing = [f for f in bm.faces if f[panel.skin] != 1 and min(dist[v] for v in f.verts) < (0.014 if soft else 0)]
    dropped = set()
    if crossing:
        centres = np.array([f.calc_center_median() for f in crossing])
        facing = np.array([f.normal for f in crossing])
        for s, _ in seams:
            d, h, i = s.locate(centres)
            test = (d < 0.012) & (h > -0.03) & (h < 0.004)
            test &= (np.abs((facing * s.n[i]).sum(1)) < 0.75) & (np.abs((facing * s.b[i]).sum(1)) > 0.4)
            if soft:
                test |= (d < 0.020) & (h > -0.03) & (h < -0.0012)
            dropped |= {f for f, t in zip(crossing, test) if t}
    for v in bm.verts:
        for k, l in enumerate(layers):
            v[l] = v.co[k]
    bmesh.ops.delete(bm, geom=list(dropped), context="FACES")
    for v in bm.verts:
        v.co.x = dist.get(v, 0.03)
    bmesh.ops.bisect_plane(
        bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=(0, 0, 0), plane_no=(1, 0, 0), clear_inner=True, dist=2e-6
    )
    edge = [e for e in bm.edges if e.is_boundary and all(abs(v.co.x) < 4e-6 for v in e.verts) and e.link_faces[0][panel.skin]]
    for v in bm.verts:
        v.co = [v[l] for l in layers]
        if v[panel.normal].length > 0:
            v[panel.normal] = v[panel.normal].normalized()
    for name in ("ox", "oy", "oz"):
        bm.verts.layers.float.remove(bm.verts.layers.float[name])
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    edge = [e for e in edge if e.is_valid]
    islands = set()
    for run in chains(edge):  # pinholes of the donor beside the slot
        if sum((b.co - a.co).length for a, b in zip(run, run[1:])) < 0.03:
            islands |= set(run)
    edge = [e for e in edge if not (e.verts[0] in islands and e.verts[1] in islands)]
    say(panel.name, "fold %.2f m of %.2f" % (sum(e.calc_length() for e in edge), sum(0.002 * len(s.c) for s, _ in seams)))
    even_rim(panel, edge)
    edge = settle(panel, edge)
    hem(panel, edge, seams)


def even_rim(panel, edges):
    for run in chains(edges):
        if len(run) < 9:
            continue
        for _ in range(3):
            old = [v.co.copy() for v in run]
            for i in range(1, len(run) - 1):
                a, b = (old[i] - old[i - 1]).length, (old[i + 1] - old[i]).length
                if a + b > 1e-7:
                    run[i].co = old[i].lerp(old[i - 1].lerp(old[i + 1], a / (a + b)), 0.5)


def quality(panel, verts):
    """1 for an equilateral triangle, 0 for a sliver, negative when it faces inwards."""
    a, b, c = (v.co for v in verts)
    n = sum((v[panel.normal] for v in verts), Vector())
    size = (b - a).length_squared + (c - b).length_squared + (a - c).length_squared
    return (b - a).cross(c - a).dot(n) * 3.4641 / max(size * n.length, 1e-14)


def settle(panel, edges):
    """Flip and relax the poor triangles beside the rim."""
    bm = panel.bm
    bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 3])
    rim = {v for e in edges for v in e.verts}
    for _ in range(30):
        near = {f for v in rim for o in [v] + [e.other_vert(v) for e in v.link_edges] for f in o.link_faces if f[panel.skin] == 1}
        turned = [f for f in near if quality(panel, f.verts) < 0.03]
        if not turned:
            break
        for f in turned:
            if not f.is_valid:
                continue
            e = max(f.edges, key=lambda e: e.calc_length())
            if len(e.link_faces) != 2 or any(g[panel.skin] != 1 or len(g.verts) != 3 for g in e.link_faces):
                continue
            (a, b), (g, h) = e.verts, e.link_faces
            c, d = (next(v for v in q.verts if v not in (a, b)) for q in (g, h))
            if c is d or bm.edges.get((c, d)) or not e.is_manifold:
                continue
            if next(l for l in g.loops if l.edge == e).vert is not a:
                a, b = b, a
            was = min(quality(panel, g.verts), quality(panel, h.verts))
            if min(quality(panel, (c, a, d)), quality(panel, (d, b, c))) > was + 1e-4:
                bmesh.utils.edge_rotate(e, True)
                for g in {g for v in (c, d) for g in v.link_faces if a in g.verts or b in g.verts}:
                    if c in g.verts and d in g.verts:
                        g[panel.skin] = 1
        turned = [f for f in near if f.is_valid and quality(panel, f.verts) < 0.03]
        for v in {v for f in turned for v in f.verts if v not in rim and not v.is_boundary}:
            ring = [e.other_vert(v).co for e in v.link_edges]
            goal = sum(ring, Vector()) / len(ring) - v.co
            n = v[panel.normal]
            v.co += (goal - n * goal.dot(n)) * 0.5
    return edges


def hem(panel, edges, seams):
    bm = panel.bm
    radius = SOFT.get(panel.name, ROLL)
    out = {}
    for e in edges:
        f = e.link_faces[0]
        a = next(l for l in f.loops if l.edge == e)
        a, b = a.vert, a.link_loop_next.vert
        for v in e.verts:
            d = (b.co - a.co).cross(v[panel.normal])
            out[v] = out.get(v, Vector()) + d
    rings = {}
    found = [s.locate(coords(out)) for s, _ in seams]
    lead = np.array([f[0] for f in found]).argmin(0)
    for k, ((v, d), which) in enumerate(zip(list(out.items()), lead)):
        n = v[panel.normal].normalized()
        d = (d - n * d.dot(n)).normalized()
        row = [(v, n)]
        for a in (30, 60, 90):
            s, c = math.sin(math.radians(a)), math.cos(math.radians(a))
            q = bm.verts.new(v.co + d * radius * s - n * radius * (1 - c))
            q[panel.normal] = n * c + d * s
            row.append((q, q[panel.normal]))
        low = bm.verts.new(v.co + d * radius - n * (radius + DEPTH))
        low[panel.normal] = d
        row.append((low, d))
        s, leads = seams[which]
        at = found[which][2][k]
        if leads and s.tail < at < len(s.c) - s.tail:
            lip = bm.verts.new(low.co + d * (s.gap + (0.035 if panel.name == REAR else 0.007)))
            lip[panel.normal] = n
        else:
            lip = None
        rings[v] = row, lip
    for e in edges:
        f = e.link_faces[0]
        a, b = e.verts
        if next(l for l in f.loops if l.edge == e).vert == a:
            a, b = b, a
        (ra, la), (rb, lb) = rings[a], rings[b]
        for i in range(4):
            q = bm.faces.new((ra[i][0], rb[i][0], rb[i + 1][0], ra[i + 1][0]))
            q[panel.roll] = 1 if i < 3 else 2
            q.material_index = 0 if i < (1 if panel.name in SOFT else 0) else 1
        if la and lb:
            q = bm.faces.new((ra[4][0], rb[4][0], lb, la))
            q[panel.roll] = 3
            q.material_index = 1


def join(a, b):
    """Close the split on a common line."""
    for s in seam(a, b, 0, extend=0):
        for p in (a, b):
            rim = list({v for e in p.rim() for v in e.verts})
            where = coords(rim)
            for v, q, d, h, i in zip(rim, where, *s.locate(where, 0.02)):
                if d < 0.006 and abs(h) < 0.006 and 1 < i < len(s.c) - 2:
                    v.co = s.c[i] + s.t[i] * ((q - s.c[i]) @ s.t[i])
                    v[p.normal] = s.n[i]


def shade(panel, me):
    """Corner normals: faired on the skin, analytic on the fold, geometric elsewhere."""
    bm = panel.bm
    bm.normal_update()
    result = []
    for f in bm.faces:
        kind = f[panel.roll]
        for loop in f.loops:
            v = loop.vert
            n = v[panel.normal]
            if kind == 1 or f[panel.skin] and kind == 0:
                m = n
            elif kind or f.calc_area() < 1e-10:
                m = f.normal
            else:
                m = sum((g.normal * g.calc_area() for g in v.link_faces if not g[panel.skin] and not g[panel.roll] and g.normal.dot(f.normal) > 0.8), Vector())
            m = m.normalized() if m.length > 1e-12 else f.normal
            result.append(m if m.length > 0.5 else n)
    return result


def store(panel):
    obj = bpy.data.objects[panel.name]
    normals = shade(panel, None)
    matrix = obj.matrix_world.copy()
    bm = panel.bm
    bm.transform(matrix.inverted())
    me = obj.data
    if SEAL not in [m.name for m in me.materials]:
        me.materials.append(bpy.data.materials[SEAL])
    obj.modifiers.clear()
    for f in bm.faces:
        f.smooth = True
    for e in bm.edges:
        e.smooth = True
    for layer in ("crease_edge",):
        old = bm.edges.layers.float.get(layer)
        if old:
            bm.edges.layers.float.remove(old)
    bm.verts.layers.float_vector.remove(bm.verts.layers.float_vector["fair"])
    bm.faces.layers.int.remove(bm.faces.layers.int["skin"])
    bm.faces.layers.int.remove(bm.faces.layers.int["roll"])
    bm.to_mesh(me)
    turn = matrix.to_3x3().transposed()
    me.normals_split_custom_set([(turn @ n).normalized() for n in normals])
    me.update()
    tidy(obj)
    say("%-36s %6d triangles" % (panel.name, sum(len(p.vertices) - 2 for p in me.polygons)))


def scraps(bm):
    """Vertices of the bits of flange the slot cut off, inside the leading edge of the rear doors."""
    left, small = set(bm.verts), []
    while left:
        piece = [left.pop()]
        for v in piece:
            for e in v.link_edges:
                w = e.other_vert(v)
                if w in left:
                    left.remove(w)
                    piece.append(w)
        if len(piece) < 100:
            small += piece
    return small


def tidy(obj):
    """Remove the faces without area, or folded through the sheet, that the slots leave behind. Shading is kept corner by corner."""
    me = obj.data
    bm = bmesh.new()
    bm.from_mesh(me)
    before = len(bm.faces)
    wires = [e for e in bm.edges if not e.link_faces]
    paint = [i for i, m in enumerate(me.materials) if m and m.name.startswith("Paint2")]
    pressed = obj.name == HATCH  # the only panel whose corners fold tightly enough to cross themselves

    def crossing():
        """Small painted faces that cross another one."""
        faces = [f for f in bm.faces if f.material_index in paint]
        bm.verts.index_update()
        tree = BVHTree.FromPolygons([v.co for v in bm.verts], [[v.index for v in f.verts] for f in faces])
        pairs = [(faces[i], faces[j]) for i, j in tree.overlap(tree) if i < j]
        return [min(p, key=lambda f: f.calc_area()) for p in pairs if set(p[0].verts).isdisjoint(p[1].verts)]

    if all(f.calc_area() > 2e-10 for f in bm.faces) and not wires and not (obj.name in REARDOORS and scraps(bm)) and not (pressed and crossing()):
        bm.free()
        return
    keep = bm.loops.layers.float_vector.new("shade")
    corners = [n.vector.copy() for n in me.corner_normals]
    for f in bm.faces:
        for l in f.loops:
            l[keep] = corners[l.index]
    bmesh.ops.delete(bm, geom=wires, context="EDGES")
    if obj.name in REARDOORS:
        bmesh.ops.delete(bm, geom=scraps(bm), context="VERTS")
    for _ in range(8):
        bmesh.ops.dissolve_degenerate(bm, dist=2e-5, edges=bm.edges[:])
        flat = [f for f in bm.faces if f.calc_area() <= 2e-10] + (crossing() if pressed else [])
        if not flat:
            break
        # A sliver with three long sides: fold it onto its shortest one.
        bmesh.ops.collapse(bm, edges=list({min(f.edges, key=lambda e: e.calc_length()) for f in flat}))
    normals = [l[keep].normalized() for f in bm.faces for l in f.loops]
    bm.loops.layers.float_vector.remove(keep)
    bm.to_mesh(me)
    bm.free()
    me.normals_split_custom_set(normals)
    me.update()
    say("%-36s %d stray faces and %d edges removed" % (obj.name, before - len(me.polygons), len(wires)))


def copy(path):
    """Give the finished panels of another scene to the open one. Both start from the same donor."""
    mine = {n: bpy.data.objects[n] for n in PANELS}
    known = {m.name: m for m in bpy.data.materials}
    with bpy.data.libraries.load(path) as (_, there):
        there.objects = list(PANELS)
    for name, new in zip(PANELS, there.objects):
        old, place = mine[name], new.matrix_basis
        parent = new.parent
        while parent:
            place = parent.matrix_basis @ new.matrix_parent_inverse @ place
            new, parent = parent, parent.parent
        gap = max(abs(a - b) for u, v in zip(old.matrix_world, place) for a, b in zip(u, v))
        assert gap < 1e-4, (name, gap)
    for name, new in zip(PANELS, there.objects):
        old = mine[name]
        wires = [m for m in old.modifiers if m.type == "WIREFRAME"]
        for m in [m for m in old.modifiers if m not in wires]:
            old.modifiers.remove(m)
        look = list(old.data.materials)
        old.data = new.data
        if wires:  # shown as clay with its edges drawn, whatever the panel is made of
            old.data.polygons.foreach_set("material_index", [0] * len(old.data.polygons))
            old.data.materials.clear()
            for m in look:
                old.data.materials.append(m)
        for i, m in enumerate(old.data.materials):
            base = re.sub(r"\.\d{3}$", "", m.name)
            if base in known:
                old.data.materials[i] = known[base]
        say("%-36s %6d faces" % (name, len(old.data.polygons)))
    bpy.data.orphans_purge(do_recursive=True)


def visible(layer):
    layer.exclude = layer.hide_viewport = False
    layer.collection.hide_viewport = False
    for c in layer.children:
        visible(c)


def run():
    hidden = {o.name: (o.hide_viewport, o.hide_get()) for o in bpy.data.objects if o.name in bpy.context.view_layer.objects}
    ready = []
    for group in SETS:
        names = group["all"]
        edit = group["edit"] or names
        for n in names:
            bpy.data.objects[n].hide_viewport = False
            bpy.data.objects[n].hide_set(False)
        bpy.context.view_layer.update()
        panels = load(names)
        find_skin(panels)
        for p in panels.values():
            for v in p.bm.verts:
                v[p.normal] = v.normal
        cuts = {n: [] for n in edit}
        for a, b, gap in SHUTS:
            if a in panels and b in panels and (a in edit or b in edit):
                lines = seam(panels[a], panels[b], gap * 0.001, 0.009 + gap * 0.0006)
                say("%-34s | %-34s %s" % (a, b, ["%.2f m" % (0.002 * len(s.c)) for s in lines]))
                for s in lines:
                    for n, lead in ((a, True), (b, False)):
                        if n in edit:
                            cuts[n].append((s, lead))
        for n in edit:
            if n == HATCH:  # dense and clean already
                continue
            refine(panels[n], CELL, None, 0.014 if n.startswith("Sport") else 0.009)
            even_faces(panels[n])
        say("skin")
        source = samples(panels), samples(panels, 0.003)
        fair(panels, edit, group["bowls"], source)
        for n in edit:
            if n != HATCH:
                refine(panels[n], CELL, None, 0.010 if n.startswith("Sport") or ROOF in n else 0.006)
                even_faces(panels[n])
        fair(panels, edit, group["bowls"], source)
        if HATCH in edit:
            recall(panels[HATCH])
        say("faired")
        for a, b in JOINS:
            if a in panels and b in panels and a in edit:
                join(panels[a], panels[b])
        for n in edit:
            if cuts[n]:
                slot(panels[n], cuts[n])
        say("slots")
        ready += [panels[n] for n in edit]
    for p in ready:
        store(p)
    for n, (a, b) in hidden.items():
        o = bpy.data.objects[n]
        o.hide_viewport = a
        o.hide_set(b)


class Archive:
    """A USDZ opened for editing in a temporary folder."""

    def __init__(self, path):
        import tempfile, zipfile
        from pxr import Usd

        self.path, self.folder = path, tempfile.mkdtemp()
        with zipfile.ZipFile(path) as z:
            z.extractall(self.folder)
            self.root = z.namelist()[0]
        self.stage = Usd.Stage.Open(os.path.join(self.folder, self.root))

    def meshes(self):
        from pxr import UsdGeom

        return [p for p in self.stage.Traverse() if p.IsA(UsdGeom.Mesh)]

    def save(self):
        import shutil
        from pxr import Sdf

        packed = os.path.join(self.folder, "packed.usdc")
        self.stage.GetRootLayer().Export(packed)
        self.stage = None
        os.replace(packed, os.path.join(self.folder, self.root))
        here = os.getcwd()
        os.chdir(self.folder)
        writer = Sdf.ZipFileWriter.CreateNew("fresh.usdz")
        writer.AddFile(self.root)
        for base, _, files in os.walk("textures"):
            for f in sorted(files):
                writer.AddFile(os.path.join(base, f))
        writer.Save()
        os.chdir(here)
        shutil.copyfile(os.path.join(self.folder, "fresh.usdz"), self.path)
        shutil.rmtree(self.folder)
        say("usdz %.1f MB" % (os.path.getsize(self.path) / 1e6))


def arrays(me):
    """Triangles, corner normals and texture coordinates of a Blender mesh."""
    me.calc_loop_triangles()

    def read(items, key, width, kind):
        out = np.empty(len(items) * width, kind)
        items.foreach_get(key, out)
        return out.reshape(-1, width) if width > 1 else out

    corner = read(me.loop_triangles, "loops", 3, np.int32).ravel()
    return dict(
        points=read(me.vertices, "co", 3, np.float32),
        tri=read(me.loop_triangles, "vertices", 3, np.int32).ravel(),
        normals=read(me.corner_normals, "vector", 3, np.float32)[corner],
        uv=read(me.uv_layers[0].data, "uv", 2, np.float32)[corner] if me.uv_layers else None,
        slots=read(me.loop_triangles, "material_index", 1, np.int32),
    )


def share(tri, normals):
    """One normal for the corners of a point that agree within 3 degrees. The app stores them once."""
    normals = unit(normals.astype(np.float64))
    left = np.arange(len(tri))
    for _ in range(12):
        if not len(left):
            break
        _, first, group = np.unique(tri[left], return_index=True, return_inverse=True)
        group = group.ravel()
        same = (normals[left] * normals[left[first]][group]).sum(1) > 0.9986
        total = np.stack([np.bincount(group[same], normals[left[same], k], len(first)) for k in range(3)], 1)
        normals[left[same]] = unit(total)[group[same]]
        left = left[~same]
    return normals


def write(prim, points, tri, normals, uv=None, slots=None, seal=None):
    from pxr import UsdGeom, UsdShade, Vt, Gf

    stage, mesh = prim.GetStage(), UsdGeom.Mesh(prim)
    mesh.GetPointsAttr().Set(Vt.Vec3fArray.FromNumpy(points))
    mesh.GetFaceVertexCountsAttr().Set(Vt.IntArray.FromNumpy(np.full(len(tri) // 3, 3, np.int32)))
    mesh.GetFaceVertexIndicesAttr().Set(Vt.IntArray.FromNumpy(tri.astype(np.int32)))
    mesh.CreateNormalsAttr().Set(Vt.Vec3fArray.FromNumpy(share(tri, normals).astype(np.float32)))
    mesh.SetNormalsInterpolation("faceVarying")
    mesh.CreateSubdivisionSchemeAttr().Set("none")
    for key in prim.GetPropertyNames():
        if key.startswith(("corner", "crease", "hole", "interpolateBoundary", "faceVaryingLinear", "triangleSub")):
            prim.RemoveProperty(key)
    mesh.CreateExtentAttr().Set([Gf.Vec3f(*map(float, points.min(0))), Gf.Vec3f(*map(float, points.max(0)))])
    for var in UsdGeom.PrimvarsAPI(prim).GetPrimvars():
        if var.GetBaseName() == "st" and uv is not None:
            if var.IsIndexed():
                var.BlockIndices()
            var.SetInterpolation("faceVarying")
            var.Set(Vt.Vec2fArray.FromNumpy(uv.astype(np.float32)))
        elif var.GetInterpolation() != "constant":
            prim.RemoveProperty(var.GetName())
    if slots is not None:
        for sub in list(prim.GetChildren()):
            stage.RemovePrim(sub.GetPath())
        if slots.any():
            paint = UsdShade.MaterialBindingAPI(prim).GetDirectBinding().GetMaterialPath()
            for key, k, target in (("Skin", 0, paint), ("Slot", 1, seal)):
                faces = Vt.IntArray.FromNumpy(np.nonzero(slots == k)[0].astype(np.int32))
                sub = UsdGeom.Subset.CreateGeomSubset(mesh, key, "face", faces, "materialBind")
                UsdShade.MaterialBindingAPI.Apply(sub.GetPrim()).Bind(UsdShade.Material(stage.GetPrimAtPath(target)))


def patch(path):
    """Replace only the painted panels in the USDZ. Every other prim is left untouched."""
    from pxr import UsdGeom, UsdShade

    pack = Archive(path)
    seal = next(p for p in pack.stage.Traverse() if p.IsA(UsdShade.Material) and p.GetName() == SEAL).GetPath()
    for name in {n for g in SETS for n in (g["edit"] or g["all"])}:
        parent = pack.stage.GetPrimAtPath("/root/" + re.sub(r"\W", "_", name))
        prim = next(c for c in parent.GetChildren() if c.IsA(UsdGeom.Mesh))
        write(prim, **arrays(bpy.data.objects[name].data), seal=seal)
    pack.save()


# Share of triangles kept. The first match wins. Wheels of the cabin and the cluster belong to other scripts.
LIGHT = [
    (r"Cabin_(Wheel|Cluster)", 1),
    (r"Shifter_Boot$|Shifter_Cap_Engraved", 0.16),
    (r"Shifter_Knob_Leather|Shifter_Chrome_Collar", 0.30),
    (r"Shifter.*Stitches", 0.35),
    (r"^Windscreen(Rear)?_Pane", 0.15),
    (r"DashUpperSkin|DashGloveDoor", 0.35),
    (r"Regulator|AirCursor|SeatHeat_.*Wheel", 0.35),
    (r"PedalRest|PedalGas_Plate", 0.45),
    (r"PrismCover", 0.60),
    (r"TyreShoulder|TyreAltShoulder", 0.5),
    (r"_Rim$", 0.75),
    (r"_Hub$", 0.50),
    (r"_Tyre(Alt)?$", 0.50),
    (r"_Casting$", 1),
    (r"Label|Legend|Monogram|Engrav", 0.8),
]


def lighten(path):
    """Fewer triangles where they cannot be seen, triangles only, normals everywhere."""
    from pxr import UsdGeom, Vt

    pack = Archive(path)
    skip = {re.sub(r"\W", "_", n) for g in SETS for n in (g["edit"] or g["all"])}
    objects = {re.sub(r"\W", "_", o.name): o for o in bpy.data.objects if o.type == "MESH"}
    before = after = 0
    old = [p for p in pack.stage.GetPrimAtPath("/root").GetChildren() if p.GetName().startswith("Cabin_Wheel")]
    size = lambda p: sum(len(UsdGeom.Mesh(m).GetPointsAttr().Get()) for m in p.GetChildren() if m.IsA(UsdGeom.Mesh)) or 1e9
    mount = min(old, key=size) if old else None  # SteeringWheel.usdz replaces them, the app looks for one to find the place
    for prim in old:
        if prim != mount:
            pack.stage.RemovePrim(prim.GetPath())
    say("steering wheels removed", len(old) - 1, "kept", mount and mount.GetName())
    for prim in pack.meshes():
        mesh, name = UsdGeom.Mesh(prim), prim.GetParent().GetName()
        counts = np.array(mesh.GetFaceVertexCountsAttr().Get())
        size = int((counts - 2).sum())
        before += size
        if name in skip:
            after += size
            continue
        if not mesh.GetNormalsAttr().Get():
            raise SystemExit("no normals: " + name)
        keep = next((k for r, k in LIGHT if re.search(r, name)), 0.36 if size > 2500 else 0.52 if size > 1200 else 0.7 if size > 600 else 1)
        vertices = np.array(mesh.GetPointsAttr().Get(), np.float32)
        subsets = [c for c in prim.GetChildren() if c.IsA(UsdGeom.Subset)]
        if keep < 1 and name in objects and not subsets and len(objects[name].data.vertices) == len(vertices):
            data = thinner(objects[name], keep)
            write(prim, data["points"], data["tri"], data["normals"], data["uv"])
            after += len(data["tri"]) // 3
        else:
            after += size
            if (counts != 3).any():
                split(prim, counts, vertices, subsets)
    say("triangles %d -> %d (painted panels unchanged here)" % (before, after))
    pack.save()


def split(prim, counts, points, subsets):
    """Triangulate in place. A quad is cut along the diagonal that bends the light least."""
    from mathutils.geometry import tessellate_polygon
    from pxr import UsdGeom, Vt

    mesh = UsdGeom.Mesh(prim)
    index = np.array(mesh.GetFaceVertexIndicesAttr().Get())
    normals = np.array(mesh.GetNormalsAttr().Get())
    if mesh.GetNormalsInterpolation() != "faceVarying":
        normals = normals[index]
    start = np.concatenate([[0], np.cumsum(counts)[:-1]])
    corners, faces = [], []
    f = np.nonzero(counts == 3)[0]
    corners.append(start[f][:, None] + np.arange(3))
    faces.append(f)
    f = np.nonzero(counts == 4)[0]
    q = start[f][:, None] + np.arange(4)
    p, n = points[index[q]], normals[q]
    bend = [(1 - (n[:, a] * n[:, b]).sum(1)) + 1e-3 * np.linalg.norm(p[:, a] - p[:, b], axis=1) / np.maximum(np.linalg.norm(p[:, 0] - p[:, 2], axis=1), 1e-9) for a, b in ((0, 2), (1, 3))]
    first = (bend[0] <= bend[1])[:, None]
    corners += [np.where(first, q[:, [0, 1, 2]], q[:, [0, 1, 3]]), np.where(first, q[:, [0, 2, 3]], q[:, [1, 2, 3]])]
    faces += [f, f]
    for f in np.nonzero(counts > 4)[0]:
        c = start[f] + np.arange(counts[f])
        shape = np.array(tessellate_polygon([[Vector(map(float, v)) for v in points[index[c]]]]))
        if not len(shape):
            continue
        a, b, d = points[index[c[shape]]].transpose(1, 0, 2)
        flip = (np.cross(b - a, d - a) * normals[c].mean(0)).sum(1).sum() < 0
        corners.append(c[shape][:, ::-1] if flip else c[shape])
        faces.append(np.full(len(shape), f))
    corners, faces = np.concatenate(corners).ravel(), np.concatenate(faces)
    uv = None
    st = UsdGeom.PrimvarsAPI(prim).GetPrimvar("st")
    if st:
        uv = np.array(st.ComputeFlattened())
        uv = uv[corners] if st.GetInterpolation() == "faceVarying" else uv[index[corners]]
    write(prim, points, index[corners], normals[corners], uv)
    for s in subsets:
        chosen = np.isin(faces, np.array(UsdGeom.Subset(s).GetIndicesAttr().Get()))
        UsdGeom.Subset(s).GetIndicesAttr().Set(Vt.IntArray.FromNumpy(np.nonzero(chosen)[0].astype(np.int32)))


def thinner(obj, keep):
    """Quadric collapse, then the original corner normals read back on the lighter mesh."""
    source = arrays(obj.data)
    shape = source["points"][source["tri"]].reshape(-1, 3, 3)
    obj.hide_viewport = False
    obj.modifiers.clear()
    m = obj.modifiers.new("Light", "DECIMATE")
    m.ratio, m.use_collapse_triangulate = keep, True
    bpy.context.view_layer.update()
    ev = obj.evaluated_get(bpy.context.evaluated_depsgraph_get())
    data = arrays(ev.to_mesh())
    ev.to_mesh_clear()
    tree = BVHTree.FromPolygons(source["points"].tolist(), source["tri"].reshape(-1, 3).tolist(), all_triangles=True)
    tris = data["points"][data["tri"]].reshape(-1, 3, 3)
    flat = unit(np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]))
    # Read slightly inside the triangle, so that a crease picks its own side.
    probe = (tris * 0.88 + tris.mean(1, keepdims=True) * 0.12).reshape(-1, 3)
    found = [tree.find_nearest(p) for p in probe.tolist()]
    hit = np.array([h[2] for h in found])
    at = np.array([h[0] for h in found])
    a, b, c = shape[hit].transpose(1, 0, 2)
    area = np.cross(b - a, c - a)
    whole = np.maximum((area**2).sum(1), 1e-30)
    v = np.clip((np.cross(at - a, c - a) * area).sum(1) / whole, 0, 1)
    w = np.clip((np.cross(b - a, at - a) * area).sum(1) / whole, 0, 1)
    near = source["normals"].reshape(-1, 3, 3)[hit]
    normals = near[:, 0] * (1 - v - w)[:, None] + near[:, 1] * v[:, None] + near[:, 2] * w[:, None]
    face = np.repeat(flat, 3, 0)
    off = (normals * face).sum(1) < 0.2
    normals[off] = face[off]
    data["normals"] = unit(normals)
    return data


def scene(name):
    """Open a scene with everything visible. Returns what was hidden."""
    bpy.ops.wm.open_mainfile(filepath=os.path.join(ART, name + ".blend"), load_ui=False)
    hidden, todo = {}, [bpy.context.view_layer.layer_collection]
    while todo:
        c = todo.pop()
        hidden[c.name] = c.exclude, c.hide_viewport, c.collection.hide_viewport
        todo += c.children
    visible(bpy.context.view_layer.layer_collection)
    return hidden


def restore(layer, hidden):
    for c in layer.children:
        c.exclude, c.hide_viewport, c.collection.hide_viewport = hidden[c.name]
        restore(c, hidden)


if __name__ == "__main__":
    model = os.environ.get("BODY_USDZ", os.path.join(ART, "Golf.usdz"))
    if "light" in args:
        scene("Atelier")
        lighten(model)
    if "usdz" in args:
        scene("Atelier")
        run()
        patch(model)
    if "save" in args:
        for name in ("Atelier", "Habitacle"):
            hidden = scene(name)
            run()
            restore(bpy.context.view_layer.layer_collection, hidden)
            bpy.ops.wm.save_mainfile()
    if "tidy" in args:
        for name in ("Atelier", "Habitacle"):
            hidden = scene(name)
            for o in bpy.data.objects:
                if o.type == "MESH" and o.name in PANELS:
                    tidy(o)
            restore(bpy.context.view_layer.layer_collection, hidden)
            bpy.ops.wm.save_mainfile()
    if "copy" in args:
        hidden = scene("Controle-3p")
        copy(os.path.join(ART, "Atelier.blend"))
        restore(bpy.context.view_layer.layer_collection, hidden)
        bpy.ops.wm.save_mainfile()
