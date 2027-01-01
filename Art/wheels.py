"""Parametric running gear. Axle centers per Volkswagen Golf IV 1999 dimension sheet."""

import bpy
import bmesh
from math import cos, sin, tau, pi
from mathutils import Matrix
from typing import NamedTuple

AXLES = [(-1.2135, 0.7565), (1.2975, 0.747)]


def geometry(name, points, faces, mat, smooth=True):
    data = bpy.data.meshes.new(name)
    data.from_pydata(points, [], faces)
    bm = bmesh.new()
    bm.from_mesh(data)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.to_mesh(data)
    bm.free()
    data.update()
    obj = bpy.data.objects.new(name, data)
    bpy.context.collection.objects.link(obj)
    data.materials.append(mat)
    if smooth:
        for p in data.polygons:
            p.use_smooth = True
    return obj


def lathe(name, profile, mat, count=128, center=(0, 0), smooth=True):
    pts, faces = [], []
    m = len(profile)
    for i in range(count):
        a = i * tau / count
        for j, (r, x) in enumerate(profile):
            pts.append((x, center[0] + r * sin(a), center[1] + r * cos(a)))
            k = i * m
            t = (i + 1) % count * m
            corner = (j + 1) % m
            faces.append((k + j, k + corner, t + corner, t + j))
    return geometry(name, pts, faces, mat, smooth)


class Wheel(NamedTuple):
    tag: str
    inches: int
    width: float  # bead seat width in inches
    et: int  # mm from wheel midplane to hub contact
    standard: tuple[int, int]
    alternative: tuple[int, int]

    @property
    def radius(self):
        return 12.7 * self.inches

    @property
    def seat(self):
        return 12.7 * self.width


# Keep the stable scene tags. Six is the Montréal II with five pairs of spokes.
STYLES = (
    Wheel("Star", 15, 6, 38, (195, 65), (205, 60)),
    Wheel("Six", 16, 6.5, 42, (205, 55), (215, 55)),
    Wheel("Mesh", 17, 7.5, 38, (225, 45), (215, 45)),
    Wheel("Aristo", 18, 7.5, 38, (225, 40), (215, 40)),
)
HUB_OFFSET = 38  # mm from AXLES reference midplane
HEIGHT = 0.311  # loaded axle height in metres


def install(parts, tag, sources, dx=0, axle=None, mirror=False):
    """Reuse mesh data at each mount. Local +X points outboard on both sides."""
    for i, (y, track) in enumerate(AXLES):
        if axle is not None and axle != i:
            continue
        for sign in (1, -1):
            corner = ("F" if i == 0 else "R") + ("L" if sign > 0 else "R")
            mat = Matrix.Translation((sign * (track + dx * 0.001), y, HEIGHT))
            if sign < 0:
                mat @= Matrix.Diagonal((-1, 1, 1, 1)) if mirror else Matrix.Rotation(pi, 4, "Z")
            for src in sources:
                obj = src if sign == 1 and i == (axle or 0) else src.copy()
                if obj != src:
                    bpy.context.collection.objects.link(obj)
                role = src.name.split("_")[-1]
                obj.name = f"{tag}_{corner}_{role}"
                obj.matrix_world = mat
                if role in ("Mount", "Shank"):
                    from wheel_alloys import MOUNT

                    obj.matrix_world @= Matrix.Translation((MOUNT * 0.001, 0, 0))
                parts.append(obj)


def wheel_set(material):
    import wheel_alloys
    import wheel_brakes
    import wheel_suspension
    import tyre_detail

    satin = material("Satin", (0.42, 0.443, 0.465), 0.74, 0.265)
    rubber = material("TyreSurface", (0.013, 0.014, 0.015), 0, 0.55)
    lettering = material("SidewallLettering", (0.023, 0.024, 0.025), 0, 0.49)
    black = material("LugRecess", (0.004, 0.005, 0.006), 0.22, 0.42)
    steel = material("HubSteel", (0.149, 0.15, 0.15), 0.79, 0.315)
    chrome = material("BrightEdge", (0.6, 0.62, 0.65), 0.9, 0.2)
    iron = material("BrakeCaliber", (0.125, 0.113, 0.096), 0.6, 0.48)
    rotor = material("TurnedRotor", (0.285, 0.264, 0.238), 0.84, 0.39)
    enamel = material("SuspensionEnamel", (0.027, 0.028, 0.033), 0.52, 0.29)
    parts = []
    for spec in STYLES:
        wheel = wheel_alloys.build(spec, satin, black, steel, chrome)
        wheel += tyre_detail.build("Tyre", spec, spec.standard, rubber, lettering)
        wheel += tyre_detail.build("TyreAlt", spec, spec.alternative, rubber, lettering)
        install(parts, spec.tag, wheel, HUB_OFFSET - spec.et)
    for axle in range(len(AXLES)):
        brakes = wheel_brakes.build(axle, steel, iron, rotor, black)
        suspension = wheel_suspension.build(axle, enamel, steel, black, chrome)
        install(parts, "Brake", brakes, axle=axle, mirror=True)
        install(parts, "Suspension", suspension, axle=axle, mirror=True)
    install(parts, "Spacer", [wheel_brakes.spacer(steel)], HUB_OFFSET)
    return parts
