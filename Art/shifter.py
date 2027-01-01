import bpy
import math
from mathutils import Vector, Matrix

TILT = math.radians(12.0)  # inclinaison du pommeau vers le conducteur
TAU = math.tau
Z0, ZTOP, CY = 0.4685, 0.633, -0.146
CAP_R, CAP_Z, DOME = 0.0158, 0.0510, 0.0011
BEZ_R, BEZ_r, DEPTH = 0.0163, 0.0011, 0.00030
ORG = Vector((0, -0.150, ZTOP - (CAP_Z * math.cos(TILT) + BEZ_R * math.sin(TILT) + BEZ_r)))
M = Matrix.Translation(ORG) @ Matrix.Rotation(-TILT, 4, "X")


def make(name, verts, faces, mat):
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(v) for v in verts], [], faces)
    me.polygons.foreach_set("use_smooth", [True] * len(me.polygons))
    me.materials.append(mat)
    me.update()
    ob = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(ob)
    return ob


def loft(rings, V, F, closed=False, caps=False):
    """Ajoute à V/F une peau tendue sur des anneaux de même résolution."""
    o, n, k = len(V), len(rings[0]), len(rings)
    for r in rings:
        V.extend(r)
    for i in range(k if closed else k - 1):
        a, b = o + i * n, o + ((i + 1) % k) * n
        F.extend((a + j, a + (j + 1) % n, b + (j + 1) % n, b + j) for j in range(n))
    if caps:
        F.append(tuple(o + j for j in reversed(range(n))))
        F.append(tuple(o + (k - 1) * n + j for j in range(n)))


def spline(c, t):
    x = max(0.0, min(1.0, t)) * (len(c) - 1)
    i = min(int(x), len(c) - 2)
    f = x - i
    q = (c[max(i - 1, 0)], c[i], c[i + 1], c[min(i + 2, len(c) - 1)])
    return tuple(
        0.5 * (2 * b + (d - a) * f + (2 * a - 5 * b + 4 * d - e) * f * f + (3 * b - a - 3 * d + e) * f**3)
        for a, b, d, e in zip(*q)
    )


def lathe(name, prof, mat, n=128, closed=False):
    V, F = [], []
    loft(
        [
            [M @ Vector((r * math.cos(TAU * j / n), r * math.sin(TAU * j / n), z)) for j in range(n)]
            for r, z in prof
        ],
        V,
        F,
        closed,
    )
    return make(name, V, F, mat)


def circle_prof(R, z, r, n=20):
    return [(R + r * math.cos(TAU * i / n), z + r * math.sin(TAU * i / n)) for i in range(n)]


def rrect(d, z, a=0.066, b=0.083, R=0.036, seg=18):
    """Rectangle arrondi rentré de d, sens trigonométrique vu de dessus."""
    out = []
    for q, (sx, sy) in enumerate(((1, 1), (-1, 1), (-1, -1), (1, -1))):
        for i in range(seg + 1):
            t = (q + i / seg) * math.pi / 2
            out.append(
                Vector((sx * (a - R) + (R - d) * math.cos(t), CY + sy * (b - R) + (R - d) * math.sin(t), z))
            )
    return out


def gap(t, c):
    return (t - c + math.pi) % TAU - math.pi


KNOB = [
    (0.0132, 0.0025),
    (0.0136, 0.0070),
    (0.0152, 0.0135),
    (0.0186, 0.0215),
    (0.0222, 0.0295),
    (0.0242, 0.0365),
    (0.0240, 0.0425),
    (0.0218, 0.0473),
    (0.0188, 0.0499),
    (0.0162, 0.0504),
]
SEAMS = (math.pi / 2, 3 * math.pi / 2)


def knob(th, t):
    r, z = spline(KNOB, t)
    w = math.sin(math.pi * min(1, max(0, t))) ** 2
    for c in SEAMS:
        r -= 0.00065 * math.exp(-((gap(th, c) * r / 0.0009) ** 2))
    r += 0.0005 * w * math.cos(2 * th)
    return M @ Vector((r * math.cos(th), r * (1 + 0.07 * w) * math.sin(th), z))


BOOT = [
    (0.0560, 0.0730, 0),
    (0.0515, 0.0680, 0.045),
    (0.0480, 0.0620, 0.17),
    (0.0405, 0.0510, 0.33),
    (0.0320, 0.0390, 0.50),
    (0.0248, 0.0290, 0.67),
    (0.0190, 0.0212, 0.83),
    (0.0152, 0.0156, 0.95),
    (0.0142, 0.0142, 1),
]
CORNER = math.atan2(0.069, 0.054)
CORNERS = (CORNER, math.pi - CORNER, math.pi + CORNER, TAU - CORNER)


def boot(th, t):
    a, b, h = spline(BOOT, t)
    t = max(0.0, min(1.0, t))
    c, s = math.cos(th), math.sin(th)
    p = 2 + 3 * (1 - t) ** 1.5
    r = (abs(c / a) ** p + abs(s / b) ** p) ** (-1 / p)
    env = max(0.0, math.sin(math.pi * t)) ** 1.3
    ph = TAU * (4.3 * t + 0.17 * math.sin(2 * th + 0.6) + 0.07 * math.sin(5 * th + 1.1))
    r += env * (0.0030 * math.sin(ph) - 0.0008 * math.cos(2 * ph))
    r += 0.0006 * env * math.sin(3 * th + 9 * t) + 0.0007 * t**3 * (1 - t) * 4 * math.cos(13 * th)
    for k in CORNERS:
        r -= 0.0009 * min(1, t * 12) * (1 - 0.5 * t) * math.exp(-((gap(th, k) * r / 0.0013) ** 2))
    z0, z1 = 0.4732, ORG.z - 0.001
    z = z0 + (z1 - z0) * h - 0.0016 * env * math.cos(ph)
    m, g = t * t * (3 - 2 * t), TILT * t
    return Vector((r * c, CY + (ORG.y - CY) * m + r * s * math.cos(g), z - r * s * math.sin(g)))


def normal(f, th, t):
    e, d = 0.004, 0.002
    return (f(th + e, t) - f(th - e, t)).cross(f(th, t + d) - f(th, t - d)).normalized()


def skin(name, f, n, k, mat):
    V, F = [], []
    loft([[f(TAU * j / n, i / k) for j in range(n)] for i in range(k + 1)], V, F)
    return make(name, V, F, mat)


def stitch(p, q, nor, r, V, F):
    """Point de fil bombé dont les extrémités plongent dans le cuir."""
    T = (q - p).normalized()
    N = (nor - T * nor.dot(T)).normalized()
    B, rings = T.cross(N), []
    for i in range(7):
        s = i / 6
        w = math.sin(math.pi * s)
        c, rr = p.lerp(q, s) + N * r * (1.15 * w - 0.5), r * (0.45 + 0.55 * w**0.5 if w > 1e-6 else 0.45)
        rings.append([c + (N * math.cos(TAU * j / 8) + B * math.sin(TAU * j / 8)) * rr for j in range(8)])
    loft(rings, V, F, caps=True)


def stitch_row(pts, pitch, length, r, V, F):
    """Répartit les points à pas constant sur une suite (position, normale)."""
    acc, nxt, start = 0.0, 0.0, None
    for (p, n), (q, _) in zip(pts, pts[1:]):
        acc += (q - p).length
        if start is None and acc >= nxt:
            start = (q, n, acc)
        elif start and acc - start[2] >= length:
            stitch(start[0], q, start[1], r, V, F)
            nxt, start = start[2] + pitch, None


def arc(cx, cy, r, a0, a1, n=14):
    return [
        (
            cx + r * math.cos(math.radians(a0 + (a1 - a0) * i / n)),
            cy + r * math.sin(math.radians(a0 + (a1 - a0) * i / n)),
        )
        for i in range(n + 1)
    ]


GLYPHS = {
    "1": [[(-0.2, 0.28), (0.05, 0.5), (0.05, -0.5)]],
    "2": [arc(0, 0.22, 0.28, 160, -35) + [(-0.29, -0.5), (0.3, -0.5)]],
    "3": [arc(0, 0.25, 0.25, 150, -90) + arc(0, -0.25, 0.25, 90, -150)],
    "4": [[(0.12, -0.5), (0.12, 0.5), (-0.3, -0.2), (0.3, -0.2)]],
    "5": [[(0.25, 0.5), (-0.2, 0.5), (-0.24, 0.06)] + arc(0, -0.2, 0.3, 130, -150)],
    "6": [[(0.14, 0.5), (-0.06, 0.28), (-0.2, 0.04)] + arc(0, -0.22, 0.28, 165, 525, 24)],
    "R": [
        [(-0.25, -0.5), (-0.25, 0.5)] + arc(0.03, 0.24, 0.26, 90, -90) + [(-0.25, -0.02)],
        [(0.02, -0.02), (0.28, -0.5)],
    ],
}


def strokes():
    """Grille en repère lecteur : u vers sa droite, v vers l'avant du véhicule."""
    X, g = (-0.0075, -0.0025, 0.0025, 0.0075), 0.0042
    S = [([(X[0], 0), (X[3], 0)], 0.00036), ([(X[0], 0), (X[0], g)], 0.00036)]
    S += [([(x, -g), (x, g)], 0.00036) for x in X[1:]]
    for ch, x, y in (
        ("R", X[0], 1),
        ("1", X[1], 1),
        ("3", X[2], 1),
        ("5", X[3], 1),
        ("2", X[1], -1),
        ("4", X[2], -1),
        ("6", X[3], -1),
    ):
        S += [([(x + a * 0.0034, y * 0.0076 + b * 0.0034) for a, b in L], 0.00027) for L in GLYPHS[ch]]
    return S


def dome(u, v):
    return CAP_Z + DOME * (1 - (u * u + v * v) / CAP_R**2)


def engraved_cap(gloss, paint):
    S, N, V, F = strokes(), 180, [], []
    B = [
        (
            min(p[0] for p in L) - 0.001,
            max(p[0] for p in L) + 0.001,
            min(p[1] for p in L) - 0.001,
            max(p[1] for p in L) + 0.001,
        )
        for L, _ in S
    ]
    for i in range(N + 1):
        for j in range(N + 1):
            a, b = 2 * i / N - 1, 2 * j / N - 1
            x, y = CAP_R * a * math.sqrt(1 - b * b / 2), CAP_R * b * math.sqrt(1 - a * a / 2)
            u, v, d = -x, -y, 1.0
            for (L, hw), (u0, u1, v0, v1) in zip(S, B):
                if u0 < u < u1 and v0 < v < v1:
                    for (ax, ay), (bx, by) in zip(L, L[1:]):
                        dx, dy = bx - ax, by - ay
                        s = max(0, min(1, ((u - ax) * dx + (v - ay) * dy) / (dx * dx + dy * dy + 1e-18)))
                        d = min(d, math.hypot(u - ax - s * dx, v - ay - s * dy) - hw)
            s = max(0, min(1, (d - 0.00018) / 0.00028))
            V.append(M @ Vector((x, y, dome(u, v) - DEPTH * (1 - s * s * (3 - 2 * s)))))
    W = N + 1
    F = [(i * W + j, (i + 1) * W + j, (i + 1) * W + j + 1, i * W + j + 1) for i in range(N) for j in range(N)]
    cap = make("Cabin_Shifter_Cap_Engraved", V, F, gloss)
    V, F = [], []

    def put(u, v):
        V.append(M @ Vector((-u, -v, dome(u, v) - DEPTH + 0.00004)))

    for L, hw in S:
        for u, v in L:
            F.append(tuple(range(len(V), len(V) + 16)))
            for k in range(16):
                put(u + hw * math.cos(TAU * k / 16), v + hw * math.sin(TAU * k / 16))
        for (ax, ay), (bx, by) in zip(L, L[1:]):
            l = math.hypot(bx - ax, by - ay)
            if l < 1e-7:
                continue
            nx, ny, k, o = -(by - ay) / l * hw, (bx - ax) / l * hw, max(1, int(l / 0.0005)), len(V)
            for i in range(k + 1):
                u, v = ax + (bx - ax) * i / k, ay + (by - ay) * i / k
                put(u - nx, v - ny)
                put(u + nx, v + ny)
            F += [(o + 2 * i, o + 2 * i + 2, o + 2 * i + 3, o + 2 * i + 1) for i in range(k)]
    return [cap, make("Cabin_Shifter_Gate_Paint", V, F, paint)]


def tune(mat, grain=0, dist=0.0001, strength=0.35, **inputs):
    """Grain procédural en coordonnées objet et réglages Principled."""
    nt = mat.node_tree
    bsdf = next((n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"), None) if nt else None
    if bsdf is None:
        return mat
    for key, val in inputs.items():
        if key.replace("_", " ") in bsdf.inputs:
            bsdf.inputs[key.replace("_", " ")].default_value = val
    if grain and "Cabin_Grain" not in nt.nodes:
        co, vo, bu = (nt.nodes.new(t) for t in ("ShaderNodeTexCoord", "ShaderNodeTexVoronoi", "ShaderNodeBump"))
        vo.name, vo.feature = "Cabin_Grain", "SMOOTH_F1"
        vo.inputs["Scale"].default_value = grain
        bu.invert = True
        bu.inputs["Strength"].default_value, bu.inputs["Distance"].default_value = strength, dist
        nt.links.new(co.outputs["Object"], vo.inputs["Vector"])
        nt.links.new(vo.outputs["Distance"], bu.inputs["Height"])
        nt.links.new(bu.outputs["Normal"], bsdf.inputs["Normal"])
    return mat


def build(material, box):
    lea = tune(material("Cabin_Shifter_Leather", (0.013, 0.0128, 0.0125), 0, 0.43), 1050, 0.00016, 0.4)
    soft = tune(material("Cabin_Shifter_BootLeather", (0.0115, 0.0113, 0.0112), 0, 0.54), 800, 0.0002, 0.45)
    chrome = material("Cabin_Shifter_Chrome", (0.80, 0.81, 0.82), 1, 0.07)
    satin = material("Cabin_Shifter_SatinChrome", (0.62, 0.63, 0.64), 1, 0.24)
    plast = tune(material("Cabin_Shifter_Plastic", (0.016, 0.016, 0.017), 0, 0.47), 1500, 0.00006, 0.25)
    gloss = tune(
        material("Cabin_Shifter_GlossBlack", (0.006, 0.006, 0.007), 0, 0.16),
        Coat_Weight=0.6,
        Coat_Roughness=0.05,
    )
    paint = material("Cabin_Shifter_WhitePaint", (0.78, 0.78, 0.76), 0, 0.42)
    thread = material("Cabin_Shifter_Thread", (0.15, 0.15, 0.155), 0, 0.68)
    obs = []
    # Cadre du soufflet : section fermée, arêtes adoucies, posé sur la console
    sec = [
        (0, Z0),
        (0, 0.4715),
        (0.0002, 0.4750),
        (0.0011, 0.4772),
        (0.0030, 0.4785),
        (0.0060, 0.4790),
        (0.0092, 0.4788),
        (0.0118, 0.4781),
        (0.0133, 0.4769),
        (0.0137, 0.4757),
        (0.0130, 0.4748),
        (0.0110, 0.4744),
        (0.0080, Z0),
    ]
    V, F = [], []
    loft([rrect(*spline(sec, i / 60)) for i in range(61)], V, F, closed=True)
    obs.append(make("Cabin_Shifter_Frame", V, F, plast))
    for name, d, z, r, mat in (
        ("Cabin_Shifter_Frame_Trim", 0.0088, 0.4787, 0.0007, satin),
        ("Cabin_Shifter_Boot_Piping", 0.0143, 0.4762, 0.0012, soft),
    ):
        V, F = [], []
        loft(
            [rrect(d - r * math.cos(TAU * i / 14), z + r * math.sin(TAU * i / 14)) for i in range(14)],
            V,
            F,
            closed=True,
        )
        obs.append(make(name, V, F, mat))
    # Soufflet plissé, coutures d'angle rabattues et surpiqûre de base
    obs.append(skin("Cabin_Shifter_Boot", boot, 384, 130, soft))
    V, F = [], []
    for c in CORNERS:
        for side in (-1, 1):
            pts = []
            for i in range(500):
                t = 0.075 + 0.86 * i / 499
                a, b, _ = spline(BOOT, t)
                th = c + side * 0.0024 / math.hypot(a * math.cos(c), b * math.sin(c))
                pts.append((boot(th, t), normal(boot, th, t)))
            stitch_row(pts, 0.0040, 0.0028, 0.00034, V, F)
    obs.append(make("Cabin_Shifter_Boot_Seam_Stitches", V, F, thread))
    V, F = [], []
    stitch_row(
        [(boot(TAU * i / 1600, 0.175), normal(boot, TAU * i / 1600, 0.175)) for i in range(1601)],
        0.0042,
        0.0029,
        0.00034,
        V,
        F,
    )
    obs.append(make("Cabin_Shifter_Boot_Hem_Stitches", V, F, thread))
    # Pommeau gainé, coutures avant et arrière en points croisés
    obs.append(skin("Cabin_Shifter_Knob_Leather", knob, 256, 80, lea))
    V, F = [], []
    for c in SEAMS:
        for i in range(15):
            t = 0.15 + 0.67 * i / 14
            w = 0.0017 / spline(KNOB, t)[0]
            for s in (-1, 1):
                stitch(
                    knob(c - s * w, t - 0.016),
                    knob(c + s * w, t + 0.016),
                    normal(knob, c + 0.12, t),
                    0.00030,
                    V,
                    F,
                )
    obs.append(make("Cabin_Shifter_Knob_Stitches", V, F, thread))
    # Bague chromée, joint noir, jonc supérieur et pastille gravée
    ring = [
        (0.0136, -0.0030),
        (0.0151, -0.0030),
        (0.0157, -0.0027),
        (0.0160, -0.0020),
        (0.0161, 0),
        (0.0160, 0.0020),
        (0.0157, 0.0031),
        (0.0151, 0.0036),
        (0.0143, 0.0037),
        (0.0134, 0.0034),
    ]
    obs.append(lathe("Cabin_Shifter_Chrome_Collar", [spline(ring, i / 45) for i in range(46)], chrome))
    obs.append(lathe("Cabin_Shifter_Collar_Gasket", circle_prof(0.0137, 0.0041, 0.0008), plast, closed=True))
    obs.append(lathe("Cabin_Shifter_Cap_Chrome_Ring", circle_prof(BEZ_R, CAP_Z, BEZ_r), chrome, 160, True))
    return obs + engraved_cap(gloss, paint)
