# Cabin_ autoradio double DIN Sony XAV-AX3005DB - Golf 4 - Blender 5.2
# Repere local : u = droite ecran (-X monde), v = haut (+Z), d = saillie (+Y)
import bpy
import math
from mathutils import Vector

ORIGIN = Vector((0.0, -0.4085, 0.674))
FACE, GLASS, KEY = 0.0185, 0.0195, 0.0203


def build(material, box):
    geo, texts = {}, []

    # ---------- materiaux ----------
    def mat(name, rgb, metal=0.0, rough=0.45, coat=0.0, emit=None, power=0.0, grain=0.0, ramp=None):
        m = material("Cabin_Sony_" + name, rgb, metal, rough)
        nt = m.node_tree
        p = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")

        def put(key, val):
            s = p.inputs.get(key)
            if s:
                s.default_value = val

        put("Coat Weight", coat)
        put("Coat Roughness", 0.03)
        if emit:
            put("Emission Color", (*emit, 1.0))
            put("Emission Strength", power)
        if grain:
            tc, no, bu = (
                nt.nodes.new(t) for t in ("ShaderNodeTexCoord", "ShaderNodeTexNoise", "ShaderNodeBump")
            )
            no.inputs["Scale"].default_value = 2600
            bu.inputs["Strength"].default_value = grain
            bu.inputs["Distance"].default_value = 0.00005
            nt.links.new(tc.outputs["Object"], no.inputs["Vector"])
            nt.links.new(no.outputs[0], bu.inputs["Height"])
            nt.links.new(bu.outputs["Normal"], p.inputs["Normal"])
        if ramp:
            tc, se, cr = (
                nt.nodes.new(t) for t in ("ShaderNodeTexCoord", "ShaderNodeSeparateXYZ", "ShaderNodeValToRGB")
            )
            for el, col in zip(cr.color_ramp.elements, ramp):
                el.color = (*col, 1.0)
            nt.links.new(tc.outputs["Generated"], se.inputs[0])
            nt.links.new(se.outputs[2], cr.inputs[0])
            nt.links.new(cr.outputs[0], p.inputs["Emission Color"])
        return m

    INK = (0.004, 0.004, 0.005)
    frame_m = mat("Trim_Black", (0.012, 0.012, 0.013), 0, 0.48, grain=0.25)
    face_m = mat("Face_Satin", (0.008, 0.008, 0.009), 0, 0.34, grain=0.12)
    glass_m = mat("Glass", (0.002, 0.002, 0.003), 0, 0.045, coat=0.6)
    key_m = mat("Keys", (0.013, 0.013, 0.014), 0, 0.30, coat=0.15)
    gap_m = mat("Gap", (0.0012, 0.0012, 0.0012), 0, 0.85)
    logo_m = mat("Logo_Silver", (0.62, 0.63, 0.65), 0.85, 0.24)
    print_m = mat("Print_Grey", (0.30, 0.31, 0.32), 0, 0.5)
    led_m = mat("Key_Backlight", (0.5, 0.5, 0.5), 0, 0.4, emit=(0.80, 0.90, 1.0), power=1.3)
    bg_m = mat(
        "UI_Background",
        INK,
        0,
        0.06,
        0.5,
        (0.01, 0.02, 0.04),
        0.8,
        ramp=((0.002, 0.004, 0.009), (0.012, 0.026, 0.052)),
    )
    tile_m = mat("UI_Tile", INK, 0, 0.06, 0.5, (0.022, 0.040, 0.068), 0.9)
    dim_m = mat("UI_Dim", INK, 0, 0.06, 0.5, (0.20, 0.27, 0.36), 0.9)
    white_m = mat("UI_White", INK, 0, 0.06, 0.5, (0.86, 0.93, 1.0), 1.5)
    hot_m = mat("UI_Accent", INK, 0, 0.06, 0.5, (1.0, 0.23, 0.025), 1.8)

    # ---------- geometrie fusionnee par groupe ----------
    def add(name, m, verts, faces, smooth):
        g = geo.setdefault(name, (m, [], [], []))
        o = len(g[1])
        g[1].extend(verts)
        g[2].extend(tuple(i + o for i in f) for f in faces)
        g[3].extend(smooth)

    def rr(cu, cv, w, h, r, n=8):
        r = max(1e-5, min(r, w / 2 - 1e-6, h / 2 - 1e-6))
        pts = []
        for k, (sx, sy) in enumerate(((1, 1), (-1, 1), (-1, -1), (1, -1))):
            for i in range(n + 1):
                a = (k + i / n) * math.pi / 2
                pts.append((cu + sx * (w / 2 - r) + r * math.cos(a), cv + sy * (h / 2 - r) + r * math.sin(a)))
        return pts

    def arc(cu, cv, r, a0=0, a1=360, n=40, full=True):
        cnt = n if full else n + 1
        return [
            (
                cu + r * math.cos(math.radians(a0 + (a1 - a0) * i / n)),
                cv + r * math.sin(math.radians(a0 + (a1 - a0) * i / n)),
            )
            for i in range(cnt)
        ]

    def loft(name, m, cu, cv, rings, caps=True):
        verts, faces = [], []
        for w, h, r, d in rings:
            verts += [(u, v, d) for u, v in rr(cu, cv, w, h, r)]
        n = len(verts) // len(rings)
        for i in range(len(rings) - 1):
            for j in range(n):
                k = (j + 1) % n
                faces.append((i * n + j, i * n + k, (i + 1) * n + k, (i + 1) * n + j))
        smooth = [True] * len(faces)
        if caps:
            faces += [tuple(reversed(range(n))), tuple(range(len(verts) - n, len(verts)))]
            smooth += [False, False]
        add(name, m, verts, faces, smooth)

    def slab(name, m, cu, cv, w, h, r, d0, d1, b, seg=5):
        rings = [(w, h, r, d0)]
        for i in range(seg + 1):
            a = i / seg * math.pi / 2
            t = b * (1 - math.cos(a))
            rings.append((w - 2 * t, h - 2 * t, r - t, d1 - b + b * math.sin(a)))
        loft(name, m, cu, cv, rings)

    def poly(name, m, pts, d):
        area = sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(pts, pts[1:] + pts[:1]))
        pts = pts if area > 0 else pts[::-1]
        add(name, m, [(u, v, d) for u, v in pts], [tuple(range(len(pts)))], [False])

    def line(name, m, pts, width, d, closed=False):
        n, verts = len(pts), []

        def unit(a, b):
            x, y = b[0] - a[0], b[1] - a[1]
            q = math.hypot(x, y) or 1.0
            return x / q, y / q

        for i, p in enumerate(pts):
            e0 = unit(pts[i - 1], p) if i or closed else unit(p, pts[1])
            e1 = unit(p, pts[(i + 1) % n]) if i < n - 1 or closed else e0
            x, y = -(e0[1] + e1[1]), e0[0] + e1[0]
            q = math.hypot(x, y) or 1.0
            x, y = x / q, y / q
            s = width / 2 / max(0.45, abs(-x * e1[1] + y * e1[0]))
            verts += [(p[0] - x * s, p[1] - y * s, d), (p[0] + x * s, p[1] + y * s, d)]
        faces = [
            (2 * i, 2 * ((i + 1) % n), 2 * ((i + 1) % n) + 1, 2 * i + 1) for i in range(n if closed else n - 1)
        ]
        add(name, m, verts, faces, [False] * len(faces))

    def text(name, m, body, u, v, size, d, align=0.5):
        texts.append((name, m, body, u, v, size, d, align))

    def skip(name, m, u, v, s, sg, d):
        for o in (-0.95, 0.05):
            poly(
                name,
                m,
                [(u + sg * s * o, v + s * 0.8), (u + sg * s * o, v - s * 0.8), (u + sg * s * (o + 0.95), v)],
                d,
            )
        line(name, m, [(u + sg * s * 1.15, v - s * 0.8), (u + sg * s * 1.15, v + s * 0.8)], s * 0.26, d)

    # ---------- cadre, facade, dalle ----------
    slab("Cabin_Radio_Cage", gap_m, 0, 0, 0.1860, 0.1040, 0.006, 0.0002, 0.0040, 0.0005)
    prof = [(0.192, 0.0)]
    prof += [
        (0.192 - 0.003 * (1 - math.cos(i * math.pi / 12)), 0.0100 + 0.0015 * math.sin(i * math.pi / 12))
        for i in range(7)
    ]
    prof += [(0.1870, 0.0115), (0.1866, 0.0111), (0.1858, 0.0111), (0.1854, 0.0115)]
    prof += [
        (0.1808 + 0.002 * (1 - math.sin(i * math.pi / 10)), 0.0115 - 0.001 * (1 - math.cos(i * math.pi / 10)))
        for i in range(6)
    ]
    prof += [(0.1808, 0.0010)]
    loft(
        "Cabin_Radio_Trim", frame_m, 0, 0, [(w, w - 0.082, 0.0106 - (0.192 - w) / 2, d) for w, d in prof], False
    )
    slab("Cabin_Radio_Faceplate", face_m, 0, 0, 0.1798, 0.0978, 0.005, 0.0040, FACE, 0.0018, 7)
    line("Cabin_Radio_Seams", gap_m, rr(0, 0.0055, 0.1736, 0.0824, 0.0033), 0.0007, FACE + 0.00005, True)
    slab("Cabin_Radio_Glass", glass_m, 0, 0.0055, 0.1730, 0.0818, 0.003, 0.0150, GLASS, 0.0007, 6)

    # ---------- interface radio retroeclairee ----------
    L = [GLASS + 0.00006 * k for k in range(7)]
    UI = "Cabin_Radio_UI_"
    poly(UI + "Background", bg_m, rr(0, 0.006, 0.150, 0.078, 0.0006), L[1])
    line(UI + "Lines", dim_m, [(-0.071, 0.0362), (0.071, 0.0362)], 0.00016, L[3])
    text(UI + "Text_White", white_m, "FM1", -0.070, 0.0406, 0.0042, L[4], 0)
    text(UI + "Text_Dim", dim_m, "RADIO", 0, 0.0406, 0.0036, L[4])
    text(UI + "Text_White", white_m, "10:24", 0.070, 0.0406, 0.0042, L[4], 1)
    for i in range(4):
        h = 0.0009 + i * 0.0007
        poly(UI + "Icons", white_m, rr(0.0500 + i * 0.0011, 0.0391 + h / 2, 0.0007, h, 0.0001, 2), L[4])
    bt = ((-0.5, 0.5), (0.5, -0.5), (0, -1), (0, 1), (0.5, 0.5), (-0.5, -0.5))
    line(UI + "Icons", white_m, [(0.0455 + x * 0.0016, 0.0406 + y * 0.0016) for x, y in bt], 0.0003, L[4])

    # vignette emetteur
    poly(UI + "Tiles", tile_m, rr(-0.053, 0.0145, 0.034, 0.034, 0.0022), L[2])
    line(UI + "Lines", dim_m, rr(-0.053, 0.0145, 0.034, 0.034, 0.0022), 0.00018, L[3], True)
    poly(UI + "Icons", white_m, arc(-0.053, 0.0170, 0.0017), L[4])
    line(UI + "Icons", white_m, [(-0.0565, 0.0045), (-0.053, 0.0160), (-0.0495, 0.0045)], 0.0007, L[4])
    line(UI + "Icons", white_m, [(-0.0551, 0.0088), (-0.0509, 0.0088)], 0.0006, L[4])
    for r in (0.0048, 0.0080, 0.0112):
        for c in (0, 180):
            line(UI + "Icons", white_m, arc(-0.053, 0.0170, r, c - 38, c + 38, 18, False), 0.0007, L[4])

    # station, frequence, recherche
    text(UI + "Text_Dim", dim_m, "RADIO HORIZON", -0.030, 0.0285, 0.0043, L[4], 0)
    text(UI + "Text_White", white_m, "98.50", -0.030, 0.0170, 0.0165, L[4], 0)
    text(UI + "Text_Dim", dim_m, "MHz", 0.0185, 0.0136, 0.0052, L[4], 0)
    text(UI + "Text_White", white_m, "Morning Light  -  Lumen", -0.030, 0.0040, 0.0038, L[4], 0)
    text(UI + "Text_Dim", dim_m, "STEREO   RDS   TA", 0.070, 0.0285, 0.0029, L[4], 1)
    for u, sg in ((0.0455, -1), (0.0630, 1)):
        poly(UI + "Tiles", tile_m, arc(u, 0.0155, 0.0068, n=56), L[2])
        line(UI + "Lines", dim_m, arc(u, 0.0155, 0.0068, n=56), 0.0002, L[3], True)
        skip(UI + "Icons", white_m, u, 0.0155, 0.0024, sg, L[4])

    # echelle de frequences
    def fu(f):
        return -0.070 + (f - 87.5) / 20.5 * 0.140

    for i in range(42):
        f = 87.5 + i * 0.5
        low = -0.0086 if f % 4 == 0 else (-0.0078 if f % 1 == 0 else -0.0070)
        line(UI + "Lines", dim_m, [(fu(f), low), (fu(f), -0.0058)], 0.00018, L[3])
    for f in range(88, 109, 4):
        text(UI + "Text_Dim", dim_m, str(f), fu(f), -0.0112, 0.0027, L[4])
    line(UI + "Accent", hot_m, [(fu(98.5), -0.0096), (fu(98.5), -0.0044)], 0.00055, L[5])
    poly(
        UI + "Accent",
        hot_m,
        [(fu(98.5) - 0.0011, -0.0040), (fu(98.5) + 0.0011, -0.0040), (fu(98.5), -0.0056)],
        L[5],
    )

    # six stations memorisees
    for i, f in enumerate(("88.20", "93.70", "98.50", "101.10", "104.30", "107.70")):
        u, on = -0.059 + i * 0.0236, i == 2
        poly(UI + "Tiles", tile_m, rr(u, -0.0235, 0.0222, 0.0130, 0.0013), L[2])
        line(
            UI + ("Accent" if on else "Lines"),
            hot_m if on else dim_m,
            rr(u, -0.0235, 0.0222, 0.0130, 0.0013),
            0.00036 if on else 0.00014,
            L[3],
            True,
        )
        text(
            UI + ("Text_Accent" if on else "Text_Dim"),
            hot_m if on else dim_m,
            "P%d" % (i + 1),
            u,
            -0.0199,
            0.0027,
            L[4],
        )
        text(UI + "Text_White", white_m, f, u, -0.0255, 0.0046, L[4])

    # ---------- touches physiques ----------
    K, ic, kv, iv = KEY + 0.00005, "Cabin_Radio_Key_Icons", -0.0420, -0.0408
    for i, lab in enumerate(("HOME", "VOL", "VOL", "SEEK", "SEEK", "VOICE")):
        u = -0.041 + i * 0.0212
        poly("Cabin_Radio_Key_Wells", gap_m, rr(u, kv, 0.0203, 0.0087, 0.0017), FACE + 0.00005)
        slab("Cabin_Radio_Keys", key_m, u, kv, 0.0195, 0.0079, 0.0014, 0.0170, KEY, 0.0006)
        text("Cabin_Radio_Key_Labels", led_m, lab, u, -0.0443, 0.0018, K)
        if i == 0:
            line(ic, led_m, [(u - 0.0019, iv), (u, iv + 0.0016), (u + 0.0019, iv)], 0.0003, K)
            line(
                ic,
                led_m,
                [
                    (u - 0.0013, iv + 0.0003),
                    (u - 0.0013, iv - 0.0014),
                    (u + 0.0013, iv - 0.0014),
                    (u + 0.0013, iv + 0.0003),
                ],
                0.0003,
                K,
            )
        elif i < 3:
            line(ic, led_m, [(u - 0.0014, iv), (u + 0.0014, iv)], 0.00036, K)
            if i == 2:
                line(ic, led_m, [(u, iv - 0.0014), (u, iv + 0.0014)], 0.00036, K + 0.00002)
        elif i < 5:
            skip(ic, led_m, u, iv, 0.0015, -1 if i == 3 else 1, K)
        else:
            poly(ic, led_m, rr(u, iv + 0.0006, 0.0011, 0.0021, 0.0005), K)
            line(ic, led_m, arc(u, iv + 0.0003, 0.0011, 180, 360, 16, False), 0.00024, K)
            line(ic, led_m, [(u, iv - 0.0008), (u, iv - 0.0015)], 0.00024, K)

    # ---------- logo a empattements, micro, reset ----------
    P = FACE + 0.00006
    S = (
        (0.86, 0.70),
        (0.80, 0.86),
        (0.62, 0.94),
        (0.42, 0.94),
        (0.21, 0.88),
        (0.13, 0.74),
        (0.21, 0.61),
        (0.42, 0.54),
        (0.64, 0.46),
        (0.81, 0.37),
        (0.87, 0.24),
        (0.78, 0.12),
        (0.56, 0.06),
        (0.36, 0.06),
        (0.18, 0.14),
        (0.10, 0.30),
    )
    O = [(1.64 + 0.50 * math.cos(a * math.pi / 24), 0.5 + 0.43 * math.sin(a * math.pi / 24)) for a in range(48)]
    strokes = [
        (S, 0.15),
        (((0.89, 0.67), (0.89, 0.98)), 0.07),
        (((0.08, 0.02), (0.08, 0.33)), 0.07),
        (((2.52, 0.04), (2.52, 0.96)), 0.13),
        (((3.28, 0.04), (3.28, 0.96)), 0.13),
        (((2.50, 0.92), (3.30, 0.08)), 0.18),
        (((2.32, 0.96), (2.70, 0.96)), 0.08),
        (((2.32, 0.04), (2.72, 0.04)), 0.08),
        (((3.08, 0.96), (3.48, 0.96)), 0.08),
        (((3.74, 0.94), (4.17, 0.46)), 0.17),
        (((4.60, 0.94), (4.17, 0.46)), 0.13),
        (((4.17, 0.50), (4.17, 0.04)), 0.17),
        (((3.58, 0.96), (3.98, 0.96)), 0.08),
        (((4.38, 0.96), (4.76, 0.96)), 0.08),
        (((3.95, 0.04), (4.39, 0.04)), 0.08),
    ]
    for k, (pts, w) in enumerate(strokes + [(O, 0.16)]):
        line(
            "Cabin_Radio_Logo",
            logo_m,
            [(-0.0825 + x * 0.0044, -0.0432 + y * 0.0044) for x, y in pts],
            w * 0.0044,
            P + k * 0.000002,
            k == len(strokes),
        )
    text("Cabin_Radio_Print", print_m, "XAV-AX3005DB", -0.0720, -0.0457, 0.0020, P)
    for v, r, lab in ((-0.0387, 0.0006, "MIC"), (-0.0435, 0.0008, "RESET")):
        poly("Cabin_Radio_Holes", gap_m, arc(0.0815, v, r, n=28), P)
        line("Cabin_Radio_Print", print_m, arc(0.0815, v, r + 0.00012, n=28), 0.00014, P, True)
        text("Cabin_Radio_Print", print_m, lab, 0.0815, v - 0.0021, 0.0016, P)

    # ---------- textes convertis en mesh, alignes sur leur encombrement ----------
    scene, temps = bpy.context.scene.collection, []
    for t in texts:
        cu = bpy.data.curves.new("Cabin_tmp_text", "FONT")
        cu.body, cu.size, cu.resolution_u = t[2], 1.0, 5
        ob = bpy.data.objects.new("Cabin_tmp_text", cu)
        scene.objects.link(ob)
        temps.append(ob)
    dg = bpy.context.evaluated_depsgraph_get()
    dg.update()
    meshes = [bpy.data.meshes.new_from_object(ob.evaluated_get(dg), depsgraph=dg) for ob in temps]
    for (name, m, _, u, v, size, d, align), me in zip(texts, meshes):
        co = [p.co.copy() for p in me.vertices]
        if co:
            x0, x1 = min(c.x for c in co), max(c.x for c in co)
            ym = (min(c.y for c in co) + max(c.y for c in co)) / 2
            ax = x0 + (x1 - x0) * align
            fs = [tuple(p.vertices) if p.normal.z > 0 else tuple(reversed(p.vertices)) for p in me.polygons]
            add(name, m, [(u + (c.x - ax) * size, v + (c.y - ym) * size, d) for c in co], fs, [False] * len(fs))
        bpy.data.meshes.remove(me)
    for ob in temps:
        cu = ob.data
        bpy.data.objects.remove(ob, do_unlink=True)
        bpy.data.curves.remove(cu)

    # ---------- creation des objets finaux ----------
    out = []
    for name, (m, verts, faces, smooth) in geo.items():
        me = bpy.data.meshes.new(name)
        me.from_pydata([(-u, d, v) for u, v, d in verts], [], faces)
        me.materials.append(m)
        me.polygons.foreach_set("use_smooth", smooth)
        me.set_sharp_from_angle(angle=math.radians(35))
        me.update()
        ob = bpy.data.objects.new(name, me)
        ob.location = ORIGIN
        scene.objects.link(ob)
        out.append(ob)
    return out
