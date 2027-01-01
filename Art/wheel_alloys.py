"""One-piece alloy designs, reconstructed from part photographs. See refs-roues.md."""

from math import asin, cos, hypot, pi, sin, tau
import roundels
from wheel_mesh import Mesh, polar, pierced_plate, stud_sectors

MOUNT = 58  # local reference plane of the adjustable pad and bolt shanks, mm


def barrel(spec, mat):
    """J flanges, bead seats, two retention humps and a recessed drop centre."""
    r, w = spec.radius, spec.seat
    # Draw from the inboard rolled rim, following the tyre side of the walls.
    profile = [
        (14, -w - 9),
        (16, -w - 7),
        (16.4, -w - 3),
        (15.8, -w - 1),
        (4, -w),
        (1, -w + 1),
        (0, -w + 4),
        (-1.6, -w + 18),
        (0, -w + 21),
        (-0.2, -w + 23),
        (-3, -w + 26),
        (-3, w - 61),
        (-4, w - 58),
        (-13, w - 51),
        (-14, w - 48),
        (-14, w - 36),
        (-13, w - 34),
        (-3, w - 27),
        (-0.4, w - 23),
        (0, w - 21),
        (-1.6, w - 18),
        (0, w - 4),
        (1, w - 1),
        (4, w),
        (15.8, w + 1),
        (16.4, w + 3),
        (16, w + 7),
        (14, w + 9),
        (10, w + 9.5),
        (7, w + 8.8),
        (-8, w - 15),
        (-8, w - 25),
        (-19, w - 34),
        (-20, w - 37),
        (-20, w - 49),
        (-18, w - 54),
        (-9, w - 61),
        (-9, -w + 12),
        (-7, -w - 5),
        (-4, -w - 8),
    ]
    mesh = Mesh()
    mesh.turn([(r + dr, x) for dr, x in profile], 100)
    return mesh.object("Rim", mat)


def crown(spec, r):
    # The disc rises from a dished pad then relaxes into the rolled lip.
    dish = {"Star": 21, "Six": 26, "Mesh": 36, "Aristo": 39}[spec.tag]
    end = spec.radius + 8
    u = min(1, max(0, (r - 42) / 68))
    v = min(1, max(0, (r - 110) / (end - 110)))
    return spec.seat + 9 + 1.8 * sin(pi * v) - dish * (1 - u * u * (3 - 2 * u))


def openings(spec):
    """Count, phase, shared spoke axis, window length and ratio of open to solid area.

    The auxiliary Avus slit and the vee between twin Montréal/VZ arms have their own
    profiles. Each pair shares the same radial boundary at the crown of the spoke.
    """
    r = spec.radius
    if spec.tag == "Star":
        return 10, pi / 5, lambda h: asin(26 / h), ((74, r + 4, 8, 3), (91, r - 7, 46, 14))
    if spec.tag == "Six":
        return 10, 0, lambda h: max(0.09, pi / 5 - asin(38 / h)), ((110, r + 4, 11, 8), (78, r - 8, 26, 21))
    if spec.tag == "Mesh":
        return 10, 0, lambda h: max(0.09, pi / 5 - asin(36 / h)), ((99, r - 12, 8, 8), (76, r - 14, 27, 21))
    return 15, 0, lambda h: pi / 15, ((78, r - 8, 11.6, 6),)


def casting(spec, mat):
    """Wrap two faces around every window, welding shared spoke edges as we go."""
    mesh = Mesh()
    count, phase, axis, profiles = openings(spec)
    step = tau / count
    outer = spec.radius + 8
    for i in range(count):
        a = phase + i * step
        narrow = i % len(profiles) == 0
        start, end, size, fillet = profiles[i % len(profiles)]
        gap = (lambda r: step - axis(r)) if not narrow else axis

        def width(r):
            if count == 15:
                return step / 2 - asin(size / r)
            if not narrow:
                # Broad window at the foot of two parallel arms.
                if spec.tag == "Star":
                    return step - asin(size / r)
                return asin(size / r)
            if spec.tag == "Star":
                return asin(size / r)
            # Vee between paired arms grows from the middle towards the outer lip.
            return max(0.038, axis(r) - asin(size / r) - 0.10 * (end - r) / (end - start))

        # Closed loop following the aperture from inner to outer radius, with quads
        # through all four fillets. At the sector perimeter t and s are shared.
        def loop(offset, depth, border=False):
            low, high = (68, outer) if border else (start - offset, end + offset)
            points = []
            for sign in (-1, 1):
                inside = sign < 0
                edge = low if inside else high
                w = gap(edge) if border else width(edge) + offset / edge
                fillet_mm = 0 if border else min((high - low) * 0.2, w * edge * 0.89, fillet + offset)
                corner = []
                for u, v in ((1, 1), (0.92, 0.62), (0.71, 0.29), (0.38, 0.08), (0, 0)):
                    dr = -sign * v * fillet_mm
                    phi = (gap(edge) if border else width(edge + dr) + offset / (edge + dr)) - (
                        1 - u
                    ) * fillet_mm / edge
                    if border:
                        phi *= 0.5 + 0.5 * u
                    corner.append((edge + dr, sign * phi))
                points.extend(corner)
                points.append((edge, 0))
                points.extend((r, -phi) for r, phi in reversed(corner))
                for t in (0.11, 0.23, 0.39, 0.61, 0.77, 0.89):
                    tangent = 0 if border else min(fillet + offset, (high - low) * 0.2)
                    r = low + tangent + (high - low - 2 * tangent) * (t if inside else 1 - t)
                    phi = gap(r) if border else width(r) + offset / r
                    points.append((r, -sign * phi))

            def vertex(r, angle):
                face = crown(spec, r)
                back = max(MOUNT, face - 22, spec.seat + min(2, r - spec.radius - 3) * 1.5)
                x = back if depth == "back" else face - depth
                return polar(r, a + angle, x)

            return mesh.ring((vertex(r, phi) for r, phi in points), weld=border)

        front = loop(0, 0, True)
        back = loop(0, "back", True)
        rings = [
            front,
            loop(3, 0.45),
            loop(1.2, 1.05),
            loop(0.3, 2.1),
            loop(0, 3.8),
            loop(-1.2, "back"),
            back,
        ]
        for strip, nxt in zip(rings, rings[1:]):
            mesh.bridge(strip, nxt)
        # Close only the inner and outer annular edges, leaving adjacent spokes welded.
        for j in (0, 17):
            mesh.bridge(front[j : j + 11], back[j : j + 11], closed=False)
    return mesh.object("Casting", mat)


def hub(spec, mat):
    """5×100 pierced hub, 57.1 mm centre bore and stepped, rounded bolt seats."""
    mesh = Mesh()
    for sector, cy, cz, angles in stud_sectors(28.55, 68.5):
        edge = [polar(r, b, crown(spec, r) - 0.06) for r, b in sector]
        pad = [polar(r, b, MOUNT) for r, b in sector]

        def bore(radius, depth):
            loop = []
            for b in angles:
                y, z = cy + radius * sin(b), cz + radius * cos(b)
                x = crown(spec, hypot(y, z)) - depth if depth < 2 else MOUNT + depth
                loop.append((x, y, z))
            return mesh.ring(loop)

        front, back = mesh.ring(edge, True), mesh.ring(pad, True)
        rings = [
            front,
            bore(17.5, 0),
            bore(16.5, 0.4),
            bore(15.6, 1.25),
            bore(13.9, 4),
            bore(12, 3),
            bore(8, 2),
            mesh.ring((MOUNT, cy + 8 * sin(b), cz + 8 * cos(b)) for b in angles),
            back,
        ]
        for p, q in zip(rings, rings[1:]):
            mesh.bridge(p, q)
        for j in (0, 12):
            mesh.bridge(front[j : j + 9], back[j : j + 9], closed=False)
    return mesh.object("Hub", mat)


def fasteners(spec, mat):
    mesh = Mesh()
    shanks = Mesh()
    for i in range(5):
        a = tau * i / 5
        center = (50 * sin(a), 50 * cos(a))
        shanks.turn(
            [(6.5, spec.et - 19 - MOUNT), (6.9, spec.et - 18 - MOUNT), (6.9, 0)], 12, center, caps=True
        )
        loops = []
        for r, x in ((6.9, -0.15), (6.9, 1.9), (8, 2), (12.1, 2.95), (12.2, 4.2), (12, 5)):
            loops.append(
                mesh.ring(
                    (MOUNT + x, center[0] + r * sin(a + j * pi / 6), center[1] + r * cos(a + j * pi / 6))
                    for j in range(12)
                )
            )
        for r, x in ((9.8, 5), (9.8, 12.4), (8.2, 13.4)):
            loops.append(
                mesh.ring(
                    (
                        MOUNT + x,
                        center[0] + r * sin(a + j * pi / 6) * (1 if j % 2 == 0 else 0.866),
                        center[1] + r * cos(a + j * pi / 6) * (1 if j % 2 == 0 else 0.866),
                    )
                    for j in range(12)
                )
            )
        mesh.loft(loops, caps=True)
    return [mesh.object("Bolt", mat, 30), shanks.object("Shank", mat)]


def build(spec, satin, black, steel, chrome):
    mount = pierced_plate("Mount", satin, 28.55, 68.5, spec.et - MOUNT, 0, 8)
    parts = [barrel(spec, satin), casting(spec, satin), hub(spec, satin), mount]
    parts.extend(fasteners(spec, steel))
    base = crown(spec, 30)
    plug = Mesh()
    plug.turn([(27.9, base - 8), (28.7, base - 6), (28.8, base), (27.5, base + 1)], 48, caps=True)
    parts.append(plug.object("Cap", black))
    parts.extend(
        roundels.make("Roundel", lambda y, z, h: ((base + 3.45) * 0.001 + h, y, z), 0.054, black, chrome, 48)
    )
    valve = Mesh()
    w = spec.seat
    alpha = pi * 4 / 5 if spec.tag == "Star" else pi
    center = ((spec.radius - 19) * sin(alpha), (spec.radius - 19) * cos(alpha))
    valve.turn(
        [(6, w - 34), (6, w - 28), (5, w - 26), (4, w - 12), (4.5, w - 11), (4.5, w - 2), (3, w - 1)],
        12,
        center,
        caps=True,
    )
    parts.append(valve.object("Valve", black))
    return parts
