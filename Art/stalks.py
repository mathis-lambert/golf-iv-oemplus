"""Commodos de colonne VW Golf IV (1J, LHD Europe, 2001) - module Blender autonome.

Gauche : clignotants, feux de route, régulateur. Droite : essuie-glaces, molette, MFA.
Toutes les cotes de détail sont en millimètres ; la conversion en mètres se fait
uniquement dans Lever. Les pictogrammes sont dessinés tels que vus par le conducteur
(x à droite, y en haut) puis projetés sur la surface analytique du levier.
"""

import math
from mathutils import Vector
from wheels import geometry

MM = 0.001
WHEEL = Vector((0.343, -0.193, 0.767))
AXIS = Vector((0.0, 0.933, 0.36))  # colonne, vers le conducteur
UP = Vector((0.0, -0.36, 0.933))
RIGHTWARD = Vector((1.0, 0.0, 0.0))  # +X véhicule = gauche du conducteur
LENGTH = 158.0  # longueur développée moyenne du bras
SPLIT, TIP = 0.795, 0.988  # joint bras/embout, plan du poussoir
INK = 0.05  # relief de la tampographie

# s, demi-hauteur, demi-épaisseur, exposant superelliptique
SECTIONS = (
    (0.00, 7.2, 6.4, 2.00),
    (0.12, 7.0, 6.0, 2.10),
    (0.26, 8.0, 6.0, 2.30),
    (0.42, 10.8, 6.9, 2.55),
    (0.62, 11.8, 7.6, 2.65),
    (0.80, 11.4, 7.8, 2.65),
    (1.00, 11.0, 7.4, 2.60),
)

_O = [(1, 0), (3, 0), (4, 1), (4, 5), (3, 6), (1, 6), (0, 5), (0, 1), (1, 0)]
GLYPHS = {
    "O": [_O],
    "0": [_O],
    "1": [[(1, 5), (2.2, 6), (2.2, 0)]],
    "2": [[(0, 5), (1, 6), (3, 6), (4, 5), (4, 4), (0, 0), (4, 0)]],
    "x": [[(0.4, 0), (3.6, 3.8)], [(0.4, 3.8), (3.6, 0)]],
    "A": [[(0, 0), (2, 6), (4, 0)], [(0.8, 2), (3.2, 2)]],
    "E": [[(4, 0), (0, 0), (0, 6), (4, 6)], [(0, 3.1), (3.3, 3.1)]],
    "F": [[(0, 0), (0, 6), (4, 6)], [(0, 3.1), (3.3, 3.1)]],
    "M": [[(0, 0), (0, 6), (2, 2.5), (4, 6), (4, 0)]],
    "N": [[(0, 0), (0, 6), (4, 0), (4, 6)]],
    "R": [[(0, 0), (0, 6), (3, 6), (4, 5), (4, 4), (3, 3), (0, 3)], [(2, 3), (4, 0)]],
    "S": [
        [(0, 1), (1, 0), (3, 0), (4, 1), (4, 2.1), (3, 3), (1, 3), (0, 3.9), (0, 5), (1, 6), (3, 6), (4, 5)]
    ],
    "T": [[(0, 6), (4, 6)], [(2, 6), (2, 0)]],
}


# --- Outils de maillage -----------------------------------------------------------
def superellipse(a, b, e, count):
    """Contour décalé d'un demi-pas : symétrique, donc obturable en quads."""

    def power(v):
        return math.copysign(abs(v) ** (2.0 / e), v)

    angles = [math.tau * (j + 0.5) / count for j in range(count)]
    return [(a * power(math.cos(t)), b * power(math.sin(t))) for t in angles]


def loft(rings, loop=False):
    """Relie des anneaux de même taille ; extrémités fermées en quads si non bouclé."""
    n, m = len(rings), len(rings[0])
    faces = [
        (i * m + j, i * m + (j + 1) % m, (i + 1) % n * m + (j + 1) % m, (i + 1) % n * m + j)
        for i in range(n if loop else n - 1)
        for j in range(m)
    ]
    if not loop:
        faces += [
            (o + j, o + j + 1, o + m - 2 - j, o + m - 1 - j)
            for o in (0, (n - 1) * m)
            for j in range(m // 2 - 1)
        ]
    return [p for ring in rings for p in ring], faces


def join(parts):
    points, faces = [], []
    for part_points, part_faces in parts:
        base = len(points)
        points += part_points
        faces += [tuple(base + i for i in face) for face in part_faces]
    return points, faces


# --- Surface analytique du levier ---------------------------------------------------
def section(s):
    """Interpolation cubique de Hermite de la table SECTIONS."""
    last = len(SECTIONS) - 1
    i = max(k for k in range(last) if SECTIONS[k][0] <= s)
    p0, p1, p2, p3 = (SECTIONS[k] for k in (max(i - 1, 0), i, i + 1, min(i + 2, last)))
    h = p2[0] - p1[0]
    u = (s - p1[0]) / h
    values = []
    for c in (1, 2, 3):
        m0 = (p2[c] - p0[c]) / (p2[0] - p0[0]) * h
        m1 = (p3[c] - p1[c]) / (p3[0] - p1[0]) * h
        values.append(
            (2 * u**3 - 3 * u * u + 1) * p1[c]
            + (u**3 - 2 * u * u + u) * m0
            + (3 * u * u - 2 * u**3) * p2[c]
            + (u**3 - u * u) * m1
        )
    return values


def bulge(q, e):
    return max(1.0 - abs(q) ** e, 0.0) ** (1.0 / e)


class Lever:
    """Bras galbé ; side = +1 à gauche du conducteur, -1 à droite."""

    def __init__(self, side):
        self.side = side
        self.prefix = "Cabin_StalkLeft" if side > 0 else "Cabin_StalkRight"
        self.pivot = WHEEL + AXIS * -0.115 + RIGHTWARD * (0.05 * side)

    def at(self, s):
        """Centre, tangente, hauteur, normale conducteur et section à l'abscisse s."""
        s = min(max(s, 0.0), 1.0)
        out = RIGHTWARD * self.side
        c = out * (0.153 * s - 0.001) + UP * (0.024 * s**1.25) + AXIS * (0.034 * s * s * (3 - 2 * s))
        t = (out * 0.153 + UP * (0.03 * s**0.25) + AXIS * (0.204 * s * (1 - s))).normalized()
        w = (UP - t * UP.dot(t)).normalized()
        return (c, t, w, w.cross(t) * self.side, *section(s))

    def ring(self, s, inset=0.0, count=48):
        c, _, w, n, a, b, e = self.at(s)
        return [c + (w * y + n * z) * MM for y, z in superellipse(a - inset, b - inset, e, count)]

    def shell(self, s0, s1, r0, r1, count, inset=0.0):
        """Coque fermée à extrémités rayonnées (r0, r1)."""
        arc = [k / 5 * math.pi / 2 for k in range(6)]
        rows = [(s0 + r0 * (1 - math.cos(t)) / LENGTH, r0 * (1 - math.sin(t))) for t in arc]
        end = [(s1 - r1 * (1 - math.cos(t)) / LENGTH, r1 * (1 - math.sin(t))) for t in reversed(arc)]
        a, b = rows[-1][0], end[0][0]
        rows += [(a + (b - a) * k / count, 0.0) for k in range(1, count)] + end
        return loft([self.ring(s, inset + i) for s, i in rows])

    def face(self, s0, front=1):
        """Repère (x écran, y, relief) sur la face conducteur, ou arrière si front=-1."""

        def surf(x, y, h):
            c, _, w, n, a, b, e = self.at(s0 - self.side * x / LENGTH)
            return c + (w * y + n * (front * (b * bulge(y / a, e) + h))) * MM

        return surf

    def edge(self, s0, sign):
        """Repère sur la tranche supérieure (+1) ou inférieure (-1)."""

        def surf(x, y, h):
            c, _, w, n, a, b, e = self.at(s0 - self.side * x / LENGTH)
            return c + (n * y + w * (sign * (a * bulge(y / b, e) + h))) * MM

        return surf

    def tip(self):
        c, t, w, n = self.at(TIP)[:4]
        return lambda x, y, h: c + (w * x + n * y + t * h) * MM


# --- Organes de commande --------------------------------------------------------------
def button(surf, a, b, height, crown=0.0, e=3.2):
    """Touche à arêtes rayonnées ; crown > 0 creuse le centre (balancier)."""
    rows = [(-1.5, 0.0), (height - 0.7, 0.05), (height - 0.35, 0.15), (height - 0.1, 0.4), (height, 0.8)]
    sizes = [(h, a - i, b - i) for h, i in rows]
    sizes += [(height, (a - 0.8) * k, (b - 0.8) * k) for k in (0.75, 0.5, 0.2)]
    return loft(
        [[surf(x, y, h + crown * (x / a) ** 2) for x, y in superellipse(p, q, e, 40)] for h, p, q in sizes]
    )


def bezel(surf, a, b, e=3.2):
    """Bague d'encadrement avec 0,3 mm de jeu autour de la touche."""
    profile = ((0.3, -0.6), (0.3, 0.15), (0.5, 0.36), (0.95, 0.36), (1.25, 0.12), (1.35, -0.6))
    return loft([[surf(x, y, h) for x, y in superellipse(a + o, b + o, e, 40)] for o, h in profile], True)


def thumbwheel(lever, s, teeth=28):
    """Molette moletée, axe normal à la face, affleurant par la tranche supérieure."""
    c, t, w, n, a = lever.at(s)[:5]
    hub = c + w * ((a - 4.6) * MM)
    profile = (
        (-2.6, 3.0),
        (-2.6, 6.2),
        (-2.3, 6.8),
        (-1.9, 7.0),
        (1.9, 7.0),
        (2.3, 6.8),
        (2.6, 6.2),
        (2.6, 3.0),
    )
    rings, count = [], teeth * 5
    for y, radius in profile:
        depth = 0.45 if abs(y) < 2.5 else 0.0
        ring = []
        for j in range(count):
            q = math.tau * (j + 0.5) / count
            r = radius - depth * (0.5 - 0.5 * math.cos(teeth * q))
            ring.append(hub + (t * (r * math.cos(q)) + w * (r * math.sin(q)) + n * y) * MM)
        rings.append(ring)
    return loft(rings)


# --- Dessin vectoriel : liste = trait, tuple (bord A, bord B) = aplat --------------------
def ribbon(surf, left, right, relief, cols, loop=False):
    rings = []
    for (ax, ay), (bx, by) in zip(left, right):
        row = [(ax + (bx - ax) * k / cols, ay + (by - ay) * k / cols) for k in range(cols + 1)]
        rings.append([surf(x, y, relief) for x, y in row] + [surf(x, y, -0.05) for x, y in reversed(row)])
    return loft(rings, loop)


def stroke(surf, path, width, relief=INK, step=0.8):
    """Trait d'épaisseur constante à onglets ; bouclé si le premier point égale le dernier."""
    closed, points = path[0] == path[-1], []
    for p, q in zip(path, path[1:]):
        p, q = Vector(p), Vector(q)
        cuts = max(1, math.ceil((q - p).length / step))
        points += [p.lerp(q, i / cuts) for i in range(cuts)]
    if not closed:
        points.append(Vector(path[-1]))
    left, right, last = [], [], len(points) - 1
    for i, p in enumerate(points):
        after = points[(i + 1) % len(points)] - p if closed or i < last else p - points[i - 1]
        before = p - points[i - 1] if closed or i else after
        d0, d1 = before.normalized(), after.normalized()
        bisector = (d0 + d1).normalized()
        offset = Vector((-bisector.y, bisector.x)) * (width / 2 / max(bisector.dot(d1), 0.45))
        left.append(p + offset)
        right.append(p - offset)
    return ribbon(surf, left, right, relief, 1, closed)


def ink(surf, shapes, x=0.0, y=0.0, width=0.5, relief=INK):
    def move(path):
        return [(px + x, py + y) for px, py in path]

    return [
        ribbon(surf, move(s[0]), move(s[1]), relief, 4)
        if isinstance(s, tuple)
        else stroke(surf, move(s), width, relief)
        for s in shapes
    ]


def arc(rx, ry, start, stop, count=16, cx=0.0, cy=0.0):
    angles = [math.radians(start + (stop - start) * k / count) for k in range(count + 1)]
    return [(cx + rx * math.cos(t), cy + ry * math.sin(t)) for t in angles]


def text(string, height):
    k, half = height / 6, (len(string) * 5.6 - 1.6) / 2
    return [
        [((px + i * 5.6 - half) * k, (py - 3) * k) for px, py in path]
        for i, char in enumerate(string)
        for path in GLYPHS[char]
    ]


def mirrored(half_heights):
    """Aplat symétrique décrit par des couples (x, demi-hauteur)."""
    return [([(x, h) for x, h in half_heights], [(x, -h) for x, h in half_heights])]


def turn_arrow(d):
    return mirrored(
        [
            (d * x, h)
            for x, h in (
                (-4, 1.3),
                (-2, 1.3),
                (0, 1.3),
                (0.01, 3),
                (1, 2.25),
                (2, 1.5),
                (3, 0.75),
                (3.96, 0.03),
            )
        ]
    )


def triangle(d):
    xs = (-1.3, -0.65, 0.0, 0.65, 1.3)
    return [([(x, d * (1.12 - 0.84 * abs(x))) for x in xs], [(x, -d) for x in xs])]


def main_beam():
    lamp = arc(4.6, 3.2, -90, 90) + arc(0.9, 3.2, 90, 270, 8)[1:-1]
    return [lamp + lamp[:1]] + [[(-6.4, y), (-2.0, y)] for y in (-2.6, -1.3, 0.0, 1.3, 2.6)]


def sweep(radius, cy, spread):
    """Balai, axe et secteur balayé."""
    blade = arc(radius, radius, 90 + spread * 0.55, 90 + spread, 1, 0, cy)[0]
    return [[(0, cy), blade], arc(radius, radius, 90 - spread, 90 + spread, 12, 0, cy)] + mirrored_disc(
        0.65, cy
    )


def mirrored_disc(r, cy=0.0):
    xs = [-r * math.cos(math.pi * k / 8) for k in range(9)]
    hs = [max(math.sqrt(max(r * r - x * x, 0.0)), 0.02) for x in xs]
    return [([(x, cy + h) for x, h in zip(xs, hs)], [(x, cy - h) for x, h in zip(xs, hs)])]


def windscreen():
    steps = [k / 6 - 1 for k in range(13)]
    glass = [(4.6 * q, 3.4 + 0.9 * (1 - q * q)) for q in steps]
    glass += [(-6.0 * q, -3.8 + 0.9 * (1 - q * q)) for q in steps]
    return [glass + glass[:1]] + sweep(4.4, -1.8, 48)


def rear_window():
    glass = superellipse(5.4, 3.9, 5.0, 32)
    return [glass + glass[:1]] + sweep(4.1, -2.0, 50)


def cruise_dial():
    ticks = [arc(r, r, q, q + 1, 1)[0] for q in (30, 90, 150) for r in (2.3, 3.4)]
    dial = [arc(3.4, 3.4, -35, 215, 24), [(0, 0), arc(2.6, 2.6, 55, 56, 1)[0]]]
    pointer = mirrored([(4.1, 0.03), (4.8, 0.55), (5.6, 1.1)])
    return dial + [ticks[i : i + 2] for i in (0, 2, 4)] + mirrored_disc(0.6) + pointer


# --- Sous-ensembles ----------------------------------------------------------------------
def boot(lever):
    """Bague soufflet entre carter de colonne et bras."""
    rows = [(k / 27, 3.7 - 3.2 * k / 27 + 0.45 * math.sin(math.tau * 4 * k / 27)) for k in range(28)]
    rings = [lever.ring(0.004 + 0.1 * q, -outset) for q, outset in rows]
    return loft(rings + [lever.ring(0.1045, 0.4)])


def mould_marks(lever):
    """Plan de joint, éjecteurs, dateur et point d'injection au dos."""
    marks = [stroke(lever.edge(0.38, sign), [(-40, 0), (40, 0)], 0.16, 0.05, 2.5) for sign in (1, -1)]
    circle = arc(2.0, 2.0, 0, 360, 24)
    circle[-1] = circle[0]
    for s in (0.36, 0.68):
        marks += ink(lever.face(s, -1), [circle], width=0.18, relief=0.07)
    clock = [circle, [(0, -1.2), (0, 1.2)], [(-0.6, 0.5), (0, 1.2), (0.6, 0.5)]]
    marks += ink(lever.face(0.52, -1), clock, width=0.2, relief=0.07)
    return marks + ink(lever.face(0.44, -1), mirrored_disc(0.8), relief=0.12)


def left_controls(lever):
    slot, tip = lever.edge(0.70, 1), lever.tip()
    ribs = [
        stroke(lambda x, y, h: slot(x, y, h + 1.9), [(x, -1.6), (x, 1.6)], 0.45, 0.3)
        for x in (-2.4, -1.2, 0.0, 1.2, 2.4)
    ]
    controls = [button(slot, 4.6, 2.7, 1.9), button(tip, 5.2, 2.4, 1.9)] + ribs
    trims = [bezel(slot, 6.6, 2.8), bezel(tip, 5.2, 2.4)]
    arrows, labels, cap = lever.face(0.45), lever.face(0.70), lever.face(0.885)
    marks = ink(arrows, turn_arrow(1), 0, 4.2) + ink(arrows, turn_arrow(-1), 0, -4.2)
    marks += ink(lever.face(0.62), main_beam(), 0, -1.5, 0.55)
    for word, x in (("OFF", -6.2), ("ON", 0.0), ("RES", 6.2)):
        marks += ink(labels, text(word, 1.8), x, 7.2, 0.3)
    marks += ink(cap, cruise_dial(), 0, 1.6, 0.45) + ink(cap, text("SET", 2.2), 0, -5.6, 0.36)
    return controls, trims, marks


def right_controls(lever):
    under, tip = lever.edge(0.885, -1), lever.tip()
    ridge = stroke(lambda x, y, h: under(x, y, h + 1.3), [(0, -1.7), (0, 1.7)], 0.6, 0.35)
    controls = [button(under, 7.2, 2.9, 1.3, 0.9), ridge, button(tip, 5.2, 2.4, 1.9)]
    trims = [bezel(under, 7.2, 2.9), bezel(tip, 5.2, 2.4), bezel(lever.edge(0.70, 1), 5.6, 2.7)]
    steps, cap = lever.face(0.525), lever.face(0.885)
    marks = ink(lever.face(0.42), windscreen(), 0, 0, 0.5)
    for word, y in (("2", 7.4), ("1", 3.7), ("0", -3.7), ("1x", -7.4)):
        marks += ink(steps, text(word, 2.4), 0, y, 0.4)
    marks += ink(steps, [[(x - 0.55, 0), (x + 0.55, 0)] for x in (-1.8, 0.0, 1.8)], width=0.5)
    marks += ink(lever.face(0.66), rear_window(), 0, -1.8, 0.5)
    marks += ink(lever.face(0.70), mirrored([(k * 1.5, 0.45 + k * 0.1) for k in range(-3, 4)]), 0, 7.0)
    marks += ink(cap, text("MFA", 2.8), 0, 1.8, 0.45)
    marks += ink(cap, triangle(1), 4.4, -5.2) + ink(cap, triangle(-1), -4.4, -5.2)
    return controls, trims, marks


def assemble(lever, mats):
    controls, trims, marks = (left_controls if lever.side > 0 else right_controls)(lever)
    parts = [
        ("Boot", [boot(lever)], "rubber", True),
        ("Body", [lever.shell(0.0, SPLIT, 0.5, 0.6, 34)], "grain", True),
        ("Seam", [lever.shell(SPLIT - 0.02, SPLIT + 0.025, 0.3, 0.3, 2, 1.1)], "rubber", True),
        ("EndCap", [lever.shell(SPLIT + 0.005, TIP, 0.6, 3.5, 10)], "grain", True),
        ("Trim", trims, "rubber", True),
        ("Controls", controls, "satin", True),
        ("MouldMarks", mould_marks(lever), "grain", False),
        ("Pictograms", marks, "pigment", False),
    ]
    if lever.side < 0:
        parts.append(("IntervalWheel", [thumbwheel(lever, 0.70)], "satin", True))
    objects = []
    for suffix, meshes, mat, smooth in parts:
        points, faces = join(meshes)
        obj = geometry(
            f"{lever.prefix}_{suffix}", [tuple(p) for p in points], faces, mats[mat], smooth=smooth
        )
        obj.location = lever.pivot
        objects.append(obj)
    return objects


def build(material, box):
    """Construit les deux commodos ; box fait partie de l'interface mais n'est pas utilisé."""
    mats = {
        "grain": material("Stalk_GrainedBlack", (0.012, 0.012, 0.013), 0.0, 0.52),
        "satin": material("Stalk_SatinBlack", (0.019, 0.019, 0.021), 0.0, 0.36),
        "rubber": material("Stalk_RubberBlack", (0.006, 0.006, 0.006), 0.0, 0.78),
        "pigment": material("Stalk_OffWhitePigment", (0.78, 0.76, 0.69), 0.0, 0.60),
    }
    return [obj for side in (1, -1) for obj in assemble(Lever(side), mats)]
