"""Pédalier sport, boîte manuelle et repose-pied fixe, échelle mètres.

Les bras, les cotes, le bombé et les plots sont estimés. Les trois leviers
partagent un axe simplifié à Y = -0.56 et Z = 0.55.
"""

from math import atan2, cos, exp, sin, tau

from mathutils import Matrix, Vector
from wheels import geometry

# nom, x, y, z, largeur, hauteur, angle X, rangs
PADS = [
    ("Clutch", 0.407, -0.454, 0.372, 0.059, 0.069, 0.41, 3),
    ("Brake", 0.29, -0.451, 0.369, 0.062, 0.069, 0.41, 3),
    ("Gas", 0.193, -0.483, 0.365, 0.045, 0.112, 0.44, 6),
    ("Rest", 0.536, -0.406, 0.374, 0.104, 0.225, 0.68, 13),
]
# nom : bombé X, bombé Y, vrillage, sens de l'asymétrie, déport X du pivot, segments par côté
STYLE = {
    "Clutch": (0.0024, 0.0016, 0.0005, 1, -0.014, 8),
    "Brake": (0.0024, 0.0016, -0.0005, -1, 0.0, 8),
    "Gas": (0.0016, 0.0034, 0.0004, 1, 0.010, 8),
    "Rest": (0.0035, 0.0030, 0.0006, -1, 0.0, 6),
}
PIVOT_Y, PIVOT_Z = -0.56, 0.55

T = 0.0018  # épaisseur de la platine alu
EDGE = 0.0022  # retrait du métal par rapport au contour du surmoulage
GAP = 0.00035  # jeu picot / logement
# Profils (retrait ou surcote radiale, z suivant la normale à la semelle)
HOLE = [(0.00015, -0.00012), (0.0, -0.00045), (0.0, -0.0013)]
RIM = [(0.00035, -0.0001), (0.0, -0.00045), (0.0, -0.00135)]
# Picot (facteur de rayon, surcote, z) : talon, fût, plan de joint, dôme
STUD = [
    (1, 0.0009, -T - 0.0006),
    (1, 0, -T + 0.0001),
    (1, 0, 0.0009),
    (1, 0.00008, 0.0011),
    (1, 0, 0.0013),
    (0.90, 0, 0.0022),
    (0.62, 0, 0.0029),
    (0.25, 0, 0.0031),
]
# Surmoulage (échelle, retrait, z) : fond, gorge, lèvre, flanc avec plan de joint, dos
MOULD = [
    (0.45, 0, -T - 0.00015),
    (1, 0.0019, -T - 0.00015),
    (1, 0.0019, -0.00075),
    (1, 0.0016, -0.0005),
    (1, 0.0010, -0.00045),
    (1, 0.00035, -0.0008),
    (1, 0.00007, -0.0015),
    (1, 0.00007, -0.0023),
    (1, 0, -0.00245),
    (1, 0.00007, -0.0026),
    (1, 0.0003, -0.0044),
    (1, 0.0010, -0.0052),
    (0.45, 0, -0.0052),
]
CARRIER = [(0.60, 0, -0.0048), (0.60, 0, -0.0064), (0.56, 0, -0.0072), (0.30, 0, -0.0080)]
SUPPORT = [(0.94, 0, -0.0049), (0.95, 0, -0.010), (0.90, 0, -0.022), (0.80, 0, -0.034), (0.74, 0, -0.036)]
# Pièces tournées autour de X (x, rayon)
HUB = [
    (-0.017, 0.0095),
    (-0.017, 0.0125),
    (-0.016, 0.0135),
    (0.016, 0.0135),
    (0.017, 0.0125),
    (0.017, 0.0095),
    (0.016, 0.0088),
    (-0.016, 0.0088),
]
BUSHING = [
    (-0.0195, 0.0068),
    (-0.0195, 0.0118),
    (-0.0172, 0.0122),
    (-0.0172, 0.0087),
    (0.0172, 0.0087),
    (0.0172, 0.0122),
    (0.0195, 0.0118),
    (0.0195, 0.0068),
]
PIN = [
    (-0.0235, 0.0045),
    (-0.0228, 0.0055),
    (-0.0222, 0.0064),
    (0.0222, 0.0064),
    (0.0228, 0.0055),
    (0.0235, 0.0045),
]


def signed_power(value, exponent):
    return (1 if value >= 0 else -1) * abs(value) ** exponent


def mix(a, b, t):
    return a + (b - a) * t


def strip(a, b):
    """Quads entre deux boucles fermées de même taille."""
    n = len(a)
    return [(a[i], a[(i + 1) % n], b[(i + 1) % n], b[i]) for i in range(n)]


def walk(nx, ny):
    """Tour antihoraire d'une grille nx par ny, depuis le coin bas de X minimal."""
    return (
        [(i, 0) for i in range(nx)]
        + [(nx, j) for j in range(ny)]
        + [(i, ny) for i in range(nx, 0, -1)]
        + [(0, j) for j in range(ny, 0, -1)]
    )


class Shell:
    """Accumule plusieurs coques fermées dans un seul maillage."""

    def __init__(self):
        self.points, self.faces = [], []

    def ring(self, points):
        start = len(self.points)
        self.points.extend(points)
        return list(range(start, len(self.points)))

    def bridge(self, rings, closed=False):
        for a, b in zip(rings, rings[1:] + rings[:1] if closed else rings[1:]):
            self.faces += strip(a, b)

    def cap(self, ring, start=0):
        """Ferme une boucle paire par des bandes parallèles, un triangle à chaque extrémité."""
        n = len(ring)
        for k in range(n // 2):
            quad = [ring[(start + d) % n] for d in (k, k + 1, -k - 1, -k)]
            self.faces.append(tuple(dict.fromkeys(quad)))

    def loft(self, sections, start=0):
        rings = [self.ring(section) for section in sections]
        self.bridge(rings)
        self.cap(rings[0], start)
        self.cap(rings[-1], start)

    def emit(self, name, pivot, mat):
        """Points relatifs au pivot : l'origine de l'objet devient l'axe de rotation."""
        obj = geometry(name, [tuple(p - pivot) for p in self.points], self.faces, mat)
        obj.location = pivot
        return obj


class Pad:
    """Repère, contour asymétrique et implantation des picots d'une semelle."""

    def __init__(self, name, x, y, z, width, height, angle, rows):
        self.prefix = "Cabin_Pedal" + name
        self.center = Vector((x, y, z))
        self.rot = Matrix.Rotation(angle, 3, "X")
        self.hw, self.hh, self.rows = width / 2, height / 2, rows
        self.bow_x, self.bow_y, self.twist, self.side, self.shift, self.seg = STYLE[name]
        raw = [self._raw(tau * i / 720) for i in range(720)]
        self.bounds = [(min(axis), max(axis)) for axis in zip(*raw)]
        # Deux colonnes de cellules ; cw et ch sont des demi-dimensions
        self.cw = (self.hw - EDGE) * 0.74 / 2
        self.ch = (self.hh - EDGE) * 0.79 / rows
        self.radius = 0.49 * self.ch
        core = max(self.cw - 0.0021 - self.radius, 0.0005)
        steps = (1, 0.6, 0.28, 0) if self.seg == 8 else (1, 0.4, 0)
        half = [core + (self.cw - core) * f for f in steps]
        self.tx = [-v for v in half] + [0.0] + half[::-1]
        self.cells = [(col, row) for row in range(rows) for col in (0, 1)]
        # Rayons reliant le bord de cellule à l'âme de la barre arrondie
        self.rays = []
        for i, j in walk(self.seg, self.seg):
            bx, by = self.tx[i], (2 * j / self.seg - 1) * self.ch
            qx = max(-core, min(core, bx))
            direction = Vector((bx - qx, by)).normalized()
            self.rays.append((qx, direction.x, direction.y))

    def _raw(self, t):
        """Superellipse polaire d'exposant variable, légèrement trapézoïdale et cisaillée."""
        c, s, m = cos(t), sin(t), self.side
        n = 6 + 0.8 * (0.6 * m * c + 0.8 * s)
        r = (abs(c) ** n + abs(s) ** n) ** (-1 / n)
        px, py = r * c, r * s
        return px * (1 + 0.03 * m * py) + 0.015 * m * py, py * (1 + 0.02 * m * px)

    def outline(self, t, inset=0.0, scale=1.0):
        """Contour recalé sur l'encombrement imposé, puis réduit."""
        (x0, x1), (y0, y1) = self.bounds
        px, py = self._raw(t)
        return (
            (2 * (px - x0) / (x1 - x0) - 1) * (self.hw * scale - inset),
            (2 * (py - y0) / (y1 - y0) - 1) * (self.hh * scale - inset),
        )

    def lift(self, x, y, z):
        """Plan de semelle (x, y, normale) vers le repère global, avec le galbe."""
        u, v = x / self.hw, y / self.hh
        bulge = self.twist * u * v - self.bow_x * u * u - self.bow_y * v * v
        return self.center + self.rot @ Vector((x, bulge + z, y))

    def node(self, i, j):
        col = min(i // self.seg, 1)
        return (
            (2 * col - 1) * self.cw + self.tx[i - col * self.seg],
            (2 * j / self.seg - self.rows) * self.ch,
        )

    def slot(self, cell, radius):
        cx = (2 * cell[0] - 1) * self.cw
        cy = (2 * cell[1] + 1 - self.rows) * self.ch
        return [(cx + q + dx * radius, cy + dy * radius) for q, dx, dy in self.rays]

    def sections(self, profile, count):
        """Boucles du contour, échantillonnage resserré dans les angles."""
        angles = [tau * i / count for i in range(count)]
        angles = [t + 0.12 * sin(4 * t) for t in angles]
        return [[self.lift(*self.outline(t, inset, scale), z) for t in angles] for scale, inset, z in profile]


def plate_shell(pad):
    """Tôle alu réellement percée : deux peaux, tranches roulées et logements débouchants."""
    xy, quads, lips, lattice = [], [], [], {}

    def add(points):
        start = len(xy)
        xy.extend(points)
        return list(range(start, len(xy)))

    def node(i, j):
        if (i, j) not in lattice:
            lattice[i, j] = add([pad.node(i, j)])[0]
        return lattice[i, j]

    seg, bore = pad.seg, pad.radius + GAP
    for cell in pad.cells:
        outer = [node(cell[0] * seg + i, cell[1] * seg + j) for i, j in walk(seg, seg)]
        collar, lip = add(pad.slot(cell, bore + 0.0011)), add(pad.slot(cell, bore + 0.0005))
        quads += strip(outer, collar) + strip(collar, lip)
        lips.append((cell, lip))
    border = [node(i, j) for i, j in walk(2 * seg, pad.rows * seg)]
    angles = [atan2(xy[i][1] / pad.hh, xy[i][0] / pad.hw) for i in border]
    rim_xy = [pad.outline(t, EDGE + 0.0009) for t in angles]
    middle = add([(mix(xy[i][0], x, 0.7), mix(xy[i][1], y, 0.7)) for i, (x, y) in zip(border, rim_xy)])
    rim = add(rim_xy)
    quads += strip(border, middle) + strip(middle, rim)

    shell = Shell()
    front = shell.ring([pad.lift(x, y, 0) for x, y in xy])
    back = shell.ring([pad.lift(x, y, -T) for x, y in xy])
    shell.faces += [tuple(front[i] for i in q) for q in quads]
    shell.faces += [tuple(back[i] for i in reversed(q)) for q in quads]

    def wall(loop, contours):
        rings = [shell.ring([pad.lift(x, y, z) for x, y in pts]) for pts, z in contours]
        shell.bridge([[front[i] for i in loop], *rings, [back[i] for i in loop]])

    for cell, lip in lips:
        wall(lip, [(pad.slot(cell, bore + dr), z) for dr, z in HOLE])
    wall(rim, [([pad.outline(t, EDGE + inset) for t in angles], z) for inset, z in RIM])
    return shell


def stud_shell(pad):
    """Tous les picots, regroupés ; le talon élargi reste visible au fond du jeu."""
    shell = Shell()
    for cell in pad.cells:
        shell.loft(
            [[pad.lift(x, y, z) for x, y in pad.slot(cell, pad.radius * f + extra)] for f, extra, z in STUD],
            start=7 * pad.seg // 2,
        )
    return shell


def mould_shell(pad):
    """Surmoulage périphérique, plus point d'injection et éjecteurs au dos."""
    shell = Shell()
    shell.loft(pad.sections(MOULD, 64))
    for fx, fy, radius in ((0, -0.78, 0.0011), (-0.45, 0.78, 0.0024), (0.45, 0.78, 0.0024)):
        shell.loft(
            [
                [
                    pad.lift(fx * pad.hw + r * cos(tau * i / 12), fy * pad.hh + r * sin(tau * i / 12), z)
                    for i in range(12)
                ]
                for r, z in ((radius, -0.0050), (radius, -0.0054), (radius * 0.8, -0.0056))
            ]
        )
    return shell


def turned(pivot, profile, count=24):
    """Bagues circulaires autour de l'axe X du pivot."""
    return [
        [pivot + Vector((x, r * cos(tau * i / count), r * sin(tau * i / count))) for i in range(count)]
        for x, r in profile
    ]


def arm_shell(pad, pivot):
    """Levier embouti : loft superelliptique sur Bézier, nervure creuse sur chaque flanc."""
    end = pad.lift(0, 0, -0.0125)
    p1 = pivot + Vector((0, 0, -0.08))
    p2 = end + pad.rot @ Vector((0, -0.03, 0.06))
    sections = []
    for k in range(23):
        t = k / 22
        s = 1 - t
        center = pivot * s**3 + p1 * (3 * s * s * t) + p2 * (3 * s * t * t) + end * t**3
        tangent = (p1 - pivot) * (s * s) + (p2 - p1) * (2 * s * t) + (end - p2) * (t * t)
        depth_axis = tangent.cross(Vector((1, 0, 0))).normalized()
        ease = t * t * (3 - 2 * t)
        half_w = mix(0.0055, 0.0075, ease)
        half_d = mix(0.0130, 0.0080, ease) + 0.0015 * exp(-(((t - 0.45) / 0.2) ** 2))
        press = 0.0020 * max(0.0, min(1.0, (t - 0.08) / 0.15, (0.92 - t) / 0.2))
        section = []
        for i in range(24):
            angle = tau * i / 24
            c, b = cos(angle), signed_power(sin(angle), 0.8)
            c = 0.0 if abs(c) < 1e-9 else c
            groove = press / (1 + (abs(b) / 0.55) ** 6) if c else 0.0
            across = signed_power(c, 0.4) * half_w - (groove if c > 0 else -groove)
            section.append(center + Vector((across, 0, 0)) + depth_axis * (b * half_d))
        sections.append(section)
    shell = Shell()
    shell.loft(sections)
    shell.bridge([shell.ring(r) for r in turned(pivot, HUB)], closed=True)
    shell.loft(pad.sections(CARRIER, 48))
    return shell


def build(material, metal, rubber):
    """Crée le pédalier et renvoie la liste des objets.

    Enfoncer une pédale : rotation_euler.x = -0.15 sur tous les objets de son préfixe.
    Ils partagent la même origine, donc l'ensemble bouge sans parentage.
    """
    steel = material("Cabin_PedalBrake_PaintedSteel", (0.018, 0.019, 0.021), 0.65, 0.42)
    zinc = material("Cabin_PedalBrake_ZincSteel", (0.42, 0.41, 0.38), 1.0, 0.34)
    polymer = material("Cabin_PedalRest_Polymer", (0.012, 0.012, 0.013), 0.0, 0.58)
    objects = []
    for spec in PADS:
        pad = Pad(*spec)
        fixed = spec[0] == "Rest"
        pivot = pad.center.copy() if fixed else Vector((pad.center.x + pad.shift, PIVOT_Y, PIVOT_Z))
        parts = [
            ("Plate", plate_shell(pad), metal),
            ("Overmould", mould_shell(pad), rubber),
            ("Studs", stud_shell(pad), rubber),
        ]
        if fixed:
            support = Shell()
            support.loft(pad.sections(SUPPORT, 64))
            parts.append(("Support", support, polymer))
        else:
            bushing, pin = Shell(), Shell()
            bushing.bridge([bushing.ring(r) for r in turned(pivot, BUSHING)], closed=True)
            pin.loft(turned(pivot, PIN))
            parts += [("Arm", arm_shell(pad, pivot), steel), ("Bushing", bushing, rubber), ("Pin", pin, zinc)]
        objects += [shell.emit(f"{pad.prefix}_{part}", pivot, mat) for part, shell, mat in parts]
    return objects
