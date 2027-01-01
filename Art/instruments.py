import bpy
from cluster_profile import outline
import math
from mathutils import Vector

# Combiné d'instruments Golf 4 TDI. Repère local (u, v, h) vu du conducteur :
# u vers la droite de l'écran (= -X), v vers le haut (= +Z), h vers le conducteur (= +Y).
CX, CZ, F = 0.343, 0.885, -0.4000  # centre du panneau, plan des cadrans
PRINT = F + 0.00015  # plan des sérigraphies
SEG = {
    "0": "abcdef",
    "1": "bc",
    "2": "abged",
    "3": "abgcd",
    "4": "fgbc",
    "5": "afgcd",
    "6": "afgedc",
    "7": "abc",
    "8": "abcdefg",
    "9": "abcdfg",
}
BAR = {
    "a": (0, 1, 0.5, 1),
    "b": (0.5, 1, 0.5, 0.5),
    "c": (0.5, 0.5, 0.5, 0),
    "d": (0, 0, 0.5, 0),
    "e": (0, 0.5, 0, 0),
    "f": (0, 1, 0, 0.5),
    "g": (0, 0.5, 0.5, 0.5),
}


def arc(cu, cv, r, a0, a1, n):
    return [
        (
            cu + r * math.cos(math.radians(a0 + (a1 - a0) * i / n)),
            cv + r * math.sin(math.radians(a0 + (a1 - a0) * i / n)),
        )
        for i in range(n + 1)
    ]


def rr(w, h, r, cu=0, cv=0, n=8):
    r = max(r, 0.0002)
    a, b = w / 2 - r, h / 2 - r
    return [
        p
        for k, (x, y) in enumerate(((a, b), (-a, b), (-a, -b), (a, -b)))
        for p in arc(cu + x, cv + y, r, 90 * k, 90 * k + 90, n)
    ]


class Batch:
    """Accumule de la géométrie fusionnée en un seul mesh."""

    def __init__(self):
        self.v, self.f, self.t = [], [], []

    def poly(self, pts, h):
        o = len(self.v)
        self.v += [(p[0], p[1], h) for p in pts]
        self.f.append(tuple(range(o, o + len(pts))))

    def loft(self, loops, cap=True):
        o, n = len(self.v), len(loops[0][0])
        for pts, h in loops:
            self.v += [(p[0], p[1], h) for p in pts]
        for k in range(len(loops) - 1):
            a, b = o + k * n, o + (k + 1) * n
            self.f += [(a + i, a + (i + 1) % n, b + (i + 1) % n, b + i) for i in range(n)]
        if cap:
            a = o + (len(loops) - 1) * n
            self.f.append(tuple(range(a, a + n)))

    def lathe(self, cu, cv, prof, n=96):
        if prof[0][0] == 0:
            o, (r, h) = len(self.v), prof[1]
            self.v.append((cu, cv, prof[0][1]))
            self.v += [(p[0], p[1], h) for p in arc(cu, cv, r, 0, 360, n)[:-1]]
            self.f += [(o, o + 1 + i, o + 1 + (i + 1) % n) for i in range(n)]
            prof = prof[1:]
        o = len(self.v)
        for r, h in prof:
            self.v += [(p[0], p[1], h) for p in arc(cu, cv, r, 0, 360, n)[:-1]]
        for k in range(len(prof) - 1):
            a, b = o + k * n, o + (k + 1) * n
            self.f += [(a + i, b + i, b + (i + 1) % n, a + (i + 1) % n) for i in range(n)]

    def band(self, cu, cv, r0, r1, a0, a1, h, n=64):
        p, q = arc(cu, cv, r0, a0, a1, n), arc(cu, cv, r1, a0, a1, n)
        for i in range(n):
            self.poly([p[i], q[i], q[i + 1], p[i + 1]], h)

    def stroke(self, p, q, w, h, ext=0.0):
        d = Vector((q[0] - p[0], q[1] - p[1])).normalized()
        a, b, s = Vector(p) - d * ext, Vector(q) + d * ext, Vector((-d.y, d.x)) * w / 2
        self.poly([a - s, b - s, b + s, a + s], h)

    def tick(self, cu, cv, a, r0, r1, w, h):
        c, s = math.cos(a), math.sin(a)
        self.stroke((cu + r0 * c, cv + r0 * s), (cu + r1 * c, cv + r1 * s), w, h)

    def lines(self, paths, u, v, s, h, w=0.00042):
        for pts in paths:
            q = [(u + x * s, v + y * s) for x, y in pts]
            for a, b in zip(q, q[1:]):
                self.stroke(a, b, w, h, w * 0.45)

    def text(self, s, u, v, cap, h=PRINT, anchor=0):
        self.t.append((s, u, v, cap, h, anchor))

    def seg(self, s, u, v, size, h, anchor=-1):
        adv = {".": 0.22, ":": 0.30}
        u -= sum(adv.get(c, 0.78) for c in s) * size * (anchor + 1) / 2
        for c in s:
            if c in adv:
                for y in (0.04,) if c == "." else (0.28, 0.72):
                    self.poly(
                        rr(0.12 * size, 0.12 * size, 0.03 * size, u + 0.04 * size, v + (y - 0.5) * size, 2), h
                    )
            for k in SEG.get(c, ""):
                x0, y0, x1, y1 = BAR[k]
                p, q = [(u + (x + 0.1 * y) * size, v + (y - 0.5) * size) for x, y in ((x0, y0), (x1, y1))]
                self.stroke(p, q, 0.126 * size, h, -0.043 * size)
            u += adv.get(c, 0.78) * size


def bake_text(batches):
    """Convertit toutes les inscriptions en mesh avec une seule mise à jour de la scène."""
    tmp, coll = {}, bpy.context.scene.collection
    for s in sorted({t[0] for b in batches for t in b.t}):
        cu = bpy.data.curves.new("Cabin_tmp_text", "FONT")
        cu.body, cu.size, cu.resolution_u, cu.offset = s, 1, 4, 0.008
        tmp[s] = bpy.data.objects.new("Cabin_tmp_text", cu)
        coll.objects.link(tmp[s])
    bpy.context.view_layer.update()
    dg, glyph = bpy.context.evaluated_depsgraph_get(), {}
    for s, ob in tmp.items():
        ev = ob.evaluated_get(dg)
        me = ev.to_mesh()
        co = [(p.co.x, p.co.y) for p in me.vertices]
        fs = [tuple(p.vertices) if p.normal.z > 0 else tuple(reversed(p.vertices)) for p in me.polygons]
        glyph[s] = (co, fs)
        ev.to_mesh_clear()
    for ob in tmp.values():
        cu = ob.data
        bpy.data.objects.remove(ob, do_unlink=True)
        bpy.data.curves.remove(cu)
    for b in batches:
        for s, u, v, cap, h, anchor in b.t:
            co, fs = glyph[s]
            if not co:
                continue
            xs, ys, k, o = [p[0] for p in co], [p[1] for p in co], cap / 0.7, len(b.v)
            x0 = (min(xs) + max(xs)) / 2 + anchor * (max(xs) - min(xs)) / 2
            y0 = (min(ys) + max(ys)) / 2
            b.v += [(u + (x - x0) * k, v + (y - y0) * k, h) for x, y in co]
            b.f += [tuple(o + i for i in f) for f in fs]


def build(material, box):
    def principled(m):
        return next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")

    def lit(name, base, emit, strength, rough=0.45):
        m = material(name, base, 0, rough)
        p = principled(m)
        p.inputs["Emission Color"].default_value = (*emit, 1)
        p.inputs["Emission Strength"].default_value = strength
        return m

    M = {
        "Plate": material("Cabin_ClusterGrain", (0.025, 0.026, 0.027), 0, 0.62),
        "Face": material("Cabin_ClusterFace", (0.009, 0.010, 0.012), 0, 0.50),
        "Rings": material("Cabin_ClusterGloss", (0.007, 0.007, 0.008), 0, 0.24),
        "Chrome": material("Cabin_ClusterChrome", (0.105, 0.108, 0.11), 0.69, 0.37),
        "Print": lit("Cabin_ClusterBlue", (0.47, 0.49, 0.505), (0.33, 0.39, 1.0), 0.24),
        "RedPrint": lit("Cabin_ClusterRed", (0.60, 0.02, 0.012), (1.0, 0.02, 0.008), 1.6),
        "Screen": lit("Cabin_ClusterLCD", (0.018, 0.020, 0.025), (0.001, 0.002, 0.004), 0.2, 0.16),
        "Ghost": lit("Cabin_ClusterLCDGhost", (0.162, 0.207, 0.28), (0.22, 0.30, 0.67), 0.34, 0.38),
        "Digits": lit("Cabin_ClusterLCDDigits", (0.003, 0.004, 0.011), (0, 0, 0), 0),
        "SignalL": material("Cabin_LeftArrow", (0.004, 0.007, 0.004), 0, 0.63),
        "SignalR": material("Cabin_RightArrow", (0.004, 0.007, 0.004), 0, 0.63),
        "MainBeam": material("Cabin_BlueBeam", (0.003, 0.005, 0.009), 0, 0.47),
    }
    needle_mat = lit("Cabin_ClusterNeedle", (0.72, 0.006, 0.016), (1.0, 0.006, 0.038), 0.43, 0.22)
    glass = material("Cabin_ClusterLens", (0.012, 0.015, 0.019), 0, 0.09)
    principled(glass).inputs["Alpha"].default_value = 0.055
    if hasattr(glass, "surface_render_method"):
        glass.surface_render_method = "BLENDED"
    nt = M["Plate"].node_tree  # grain fin du plastique moulé
    tc, no, bu = [nt.nodes.new("ShaderNode" + k) for k in ("TexCoord", "TexNoise", "Bump")]
    no.inputs["Scale"].default_value = 1800
    bu.inputs["Strength"].default_value, bu.inputs["Distance"].default_value = 0.18, 0.0002
    nt.links.new(tc.outputs["Object"], no.inputs["Vector"])
    nt.links.new(no.outputs[0], bu.inputs["Height"])
    nt.links.new(bu.outputs["Normal"], principled(M["Plate"]).inputs["Normal"])
    B, needles = {k: Batch() for k in M}, []
    P, R, D = B["Print"], B["RedPrint"], B["Digits"]

    def frame(b, w, h, r, cv, prof, cap=False):
        b.loft([(rr(w - 2 * i, h - 2 * i, r - i, 0, cv), y) for i, y in prof], cap)

    # Fond grainé, jonc périphérique arrondi
    B["Plate"].loft([(outline(i), y) for i, y in [(2, -0.410), (2, -0.403), (1, -0.401), (0.4, -0.4008)]])

    def well(cu, cv, r, n):
        """Cadran creux : disque à gradin, liseré chromé et tunnel mouluré."""
        B["Face"].lathe(cu, cv, [(0, F - 0.00018), (r * 0.46, F - 0.00018), (r * 0.468, F), (r, F)], n)
        B["Rings"].lathe(
            cu,
            cv,
            [
                (r, F - 0.0005),
                (r + 0.0006, F + 0.0013),
                (r + 0.0015, F + 0.0020),
                (r + 0.0023, F + 0.0014),
                (r + 0.0028, F - 0.0010),
            ],
            n,
        )

    def needle(name, cu, cv, deg, tip, tail, w, hub):
        b, c, s = Batch(), math.cos(math.radians(deg)), math.sin(math.radians(deg))

        def loop(k, e):
            pts = (
                (-tail + e, -w * k * 0.57),
                (tip - e, -w * 0.28 * k),
                (tip - e, w * 0.28 * k),
                (-tail + e, w * k * 0.57),
            )
            return [(cu + x * c - y * s, cv + x * s + y * c) for x, y in pts]

        # A continuous illuminated strip passes over the spindle cap.
        b.loft([(loop(1, 0), -0.3920), (loop(1, 0), -0.3913), (loop(0.70, 0.0002), -0.3910)])
        needles.append((name, b, (cu, cv, -0.3962)))
        B["Rings"].lathe(
            cu,
            cv,
            [
                (0, -0.3921),
                (hub * 0.55, -0.3922),
                (hub * 0.85, -0.3927),
                (hub * 0.97, -0.3936),
                (hub, -0.3948),
                (hub, F - 0.0004),
            ],
            48,
        )

    # Two distinct scales. The last division of the diesel tachometer is unnumbered.
    for cu, count, major, step in [(-0.1, 55, 10, 1), (0.1, 26, 2, 10)]:
        cv = -0.005
        well(cu, cv, 0.063, 160)
        tach = cu < 0
        for i in range(count + 1):
            if tach and i < 47 and i % 2:
                continue
            a = math.radians(220 - (264 if tach else 260) * i / count)
            thick = i % major == 0 or (tach and i >= 47)
            r0 = 0.0539
            w = 0.00164 if thick else 0.00066
            red = (tach and i >= 47 and i != 50) or (not tach and i in (3, 5))
            (R if red else P).tick(cu, cv, a, r0, 0.0603, w, PRINT)
            if i % major == 0:
                r = 0.046 if tach or i < 10 else 0.0438
                P.text(str(i * step), cu + r * math.cos(a), cv + r * math.sin(a), 0.0063)
    P.text("1/min", -0.139, -0.022, 0.0031)
    P.text("x100", -0.139, -0.026, 0.0031)
    P.text("km/h", 0.058, -0.028, 0.0032)
    needle("RPM", -0.1, -0.005, 220, 0.057, 0.010, 0.0032, 0.0083)
    needle("Speed", 0.1, -0.005, 220, 0.057, 0.010, 0.0032, 0.0083)
    # Température et carburant sur un seul fond sérigraphié à deux lobes.
    shared = [
        (-0.047, 0.038),
        (-0.047, 0.055),
        (-0.042, 0.060),
        (-0.033, 0.065),
        (-0.025, 0.066),
        (-0.016, 0.065),
        (-0.010, 0.061),
        (-0.005, 0.058),
        (0.005, 0.058),
        (0.010, 0.061),
        (0.016, 0.065),
        (0.025, 0.066),
        (0.033, 0.065),
        (0.042, 0.060),
        (0.047, 0.055),
        (0.047, 0.038),
        (0.046, 0.037),
        (-0.046, 0.037),
    ]
    B["Face"].loft([(shared[::-1], F - 0.001), (shared[::-1], F)])
    for cu, key in [(-0.025, "Coolant"), (0.025, "Fuel")]:
        for i in range(11):
            angle = math.radians(136 - i * 9.2)
            red = i > 8 if cu < 0 else i == 0
            (R if red else P).tick(cu, 0.036, angle, 0.0215, 0.0267, 0.00135 if i % 5 == 0 else 0.0008, PRINT)
        needle(key, cu, 0.036, 136, 0.024, 0.003, 0.0026, 0.0075)
    P.text("90", -0.025, 0.054, 0.0055)
    P.text("130°C", -0.014, 0.047, 0.0050)
    P.text("1/2", 0.025, 0.053, 0.0051)
    P.text("1/1", 0.037, 0.046, 0.0051)
    P.lines(
        [
            [(0, 1), (0, -0.55)],
            [(-1, -0.67), (-0.4, -0.5), (0.2, -0.7), (0.94, -0.5)],
            [(-1, -1), (-0.4, -0.83), (0.2, -1), (0.94, -0.83)],
            [(0, 0.3), (0.48, 0.3)],
            [(0, 0.73), (0.48, 0.73)],
        ],
        -0.040,
        0.046,
        0.0035,
        PRINT,
        0.00049,
    )
    P.lines(
        [
            [(-0.8, -1), (-0.8, 0.9), (0.25, 0.9), (0.25, -1), (-0.8, -1)],
            [(-0.8, 0.0), (0.25, 0.0)],
            [(0.25, 0.25), (0.55, 0.15), (0.55, -0.56), (0.9, -0.56), (0.9, 0.65), (0.55, 0.95)],
        ],
        0.010,
        0.045,
        0.0035,
        PRINT,
        0.00055,
    )
    arrow = [(-1, 0), (-0.1, -0.8), (-0.1, -0.42), (0.9, -0.42), (0.9, 0.42), (-0.1, 0.42), (-0.1, 0.8)]
    for s, tag in [(-1, "SignalL"), (1, "SignalR")]:
        B[tag].poly([(0.056 * s - 0.006 * s * x, 0.055 + 0.006 * y) for x, y in arrow][::-s], F + 0.0001)
    B["Rings"].lathe(0, 0.028, [(0, F), (0.005, F), (0.006, F - 0.001)])
    B["MainBeam"].lines(
        [[(-0.05, -0.7), (-0.05, 0.7)] + arc(-0.05, 0, 0.7, 90, -90, 12)]
        + [[(-1, y), (-0.28, y)] for y in (-0.6, -0.2, 0.2, 0.6)],
        0,
        0.028,
        0.0046,
        PRINT,
        0.00064,
    )
    frame(
        B["Rings"],
        0.054,
        0.075,
        0.005,
        -0.020,
        [(0, F - 0.0011), (0.0006, F + 0.0003), (0.002, F + 0.0006), (0.0023, F - 0.0004)],
    )
    B["Screen"].poly(rr(0.05, 0.071, 0.003, 0, -0.020), F - 0.00022)
    for x in (-0.10, 0.10):
        B["Rings"].poly(rr(0.048, 0.0205, 0.0025, x, -0.044), F + 0.0003)
        B["Ghost"].poly(rr(0.044, 0.018, 0.002, x, -0.044), F + 0.0005)
        cu = 0.053 * (1 if x > 0 else -1)
        B["Rings"].lathe(
            cu,
            -0.059,
            [
                (0, -0.360),
                (0.0032, -0.360),
                (0.004, -0.361),
                (0.004, -0.393),
                (0.0058, -0.396),
                (0.006, -0.401),
            ],
            64,
        )
        B["Chrome"].lathe(cu, -0.059, [(0, -0.3597), (0.0031, -0.3597), (0.0036, -0.3603)], 48)
    D.seg("12:05", -0.098, -0.044, 0.0084, F + 0.0006, 0)
    D.seg("121898", 0.102, -0.0402, 0.0061, F + 0.0006, 0)
    D.seg("311.0", 0.106, -0.048, 0.0058, F + 0.0006, 0)
    D.text("km", 0.082, -0.049, 0.0028, F + 0.0006)
    lens = Batch()
    lens.loft([(outline(-1.3, 1 - 0.94 * t / 16), -0.384 + 0.006 * (1 - (1 - t / 16) ** 2)) for t in range(17)])
    bake_text(B.values())
    out = []

    def emit(name, b, mat, pivot=(0, 0, -0.4)):
        ou, ov, oh = pivot
        me = bpy.data.meshes.new(name)
        me.from_pydata([(ou - u, h - oh, v - ov) for u, v, h in b.v], [], b.f)
        me.materials.append(mat)
        me.polygons.foreach_set("use_smooth", [True] * len(me.polygons))
        me.update()
        me.set_sharp_from_angle(angle=math.radians(38))
        ob = bpy.data.objects.new(name, me)
        ob.location = (CX - ou, oh, CZ + ov)
        bpy.context.collection.objects.link(ob)
        out.append(ob)

    for k, b in B.items():
        emit("Cabin_Cluster_" + k, b, M[k])
    for name, b, pivot in needles:  # origine au pivot : rotation Y animable
        emit("Cabin_Cluster_Needle_" + name, b, needle_mat, pivot)
    emit("Cabin_Cluster_Lens", lens, glass)
    return out
