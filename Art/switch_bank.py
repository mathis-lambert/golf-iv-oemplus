"""Centre air vent lower rail. Three openings, two pairs and one hazard switch.
All positions are estimated from face-on photographs of the removed assembly.
"""

from math import cos, sin, tau, pi
from wheels import geometry
from switch_geometry import face, outline, sweep, stroke
from finishes import grain


def _mount(stack, name, centre, mesh, mat):
    points, faces = mesh
    origin = face(centre, 0, 0)
    part = geometry("Cabin_" + name, [v - origin for v in points], faces, mat)
    part.location = origin
    part.data.set_sharp_from_angle(angle=0.56)
    stack.parts.append(part)
    return part


def _rail(stack):
    # The shoulders around the centre key are part of the moulding. Each socket
    # returns into its own well, matching the small radii on the actual carrier.
    for sign in (-1, 0, 1):
        cx = sign * 65.1
        shoulder = 22.65
        width = 87.1 if sign else 45.3
        opening = 80.1 if sign else 39.9
        outer = (shoulder + width / 2) * sign
        rows = []
        for shrink, depth in [
            (0, -18),
            (0, -2),
            (0.13, -1.47),
            (0.39, -1.1),
            (0.94, -0.96),
            (1.3, -0.96),
        ]:
            x = outer - sign * shrink / 2
            path = outline(width - shrink * abs(sign), 34.3 - 2 * shrink, 5.1 - shrink, 0.01, sign, x)
            rows.append([face(u, depth, v - 1.2) for u, v in path])
        for lip, depth in [(0.92, -0.96), (0.66, -0.96), (0.28, -1.06), (0.07, -1.3), (0, -1.71), (0, -18)]:
            path = outline(opening + 2 * lip, 26.55 + 2 * lip, 3.8 + lip, 3.8 + lip, 1, cx)
            rows.append([face(u, depth, v) for u, v in path])
        _mount(stack, "SwitchFrame", cx, sweep(rows, True), stack.abs)
        back = [[face(u, d, v) for u, v in outline(opening + 1, 27.5, 3.8, 3.8, 1, cx)] for d in (-19, -17)]
        _mount(stack, "SwitchBack", cx, sweep(back, False), stack.dark)
    # Padded reveal below the black insert. The return meets the top of the cup tray.
    rows = []
    for i in range(-48, 49):
        x = i * 109.3 / 48
        rows.append(
            [
                face(x, y, z)
                for z, y in [
                    (-21.9, -28),
                    (-17.8, -28),
                    (-17.8, -4),
                    (-18.05, -2.1),
                    (-18.7, -1.4),
                    (-19.5, -1.05),
                    (-20.9, -1.1),
                    (-21.75, -1.65),
                    (-22.3, -3),
                    (-22.7, -10),
                ]
            ]
        )
    _mount(stack, "SwitchFrameLip", 0, sweep(rows, False), stack.soft)


def _dish(v):
    return -1.32 + 0.020 * v * v


def _button(stack, name, x, outer, mat):
    radius = 3.2
    width = 38.6 if x == 0 else 39.05
    rows = []
    for inset, depth in [
        (0, -16),
        (0, -0.7),
        (0.045, -0.43),
        (0.16, -0.21),
        (0.39, -0.06),
        (0.69, 0),
        (0.96, 0),
    ]:
        path = outline(
            width - 2 * inset,
            25.25 - 2 * inset,
            radius - inset,
            max(0.12, 0.6 - inset) if outer else radius - inset,
            outer,
        )
        rows.append([face(x + u, depth, v) for u, v in path])
    # Concave cylindrical finger well, with two distinct return flanks.
    for inset, blend in [(0, 0), (0.18, 0.01), (0.37, 0.08), (0.54, 0.42), (0.76, 0.87), (1, 1)]:
        path = outline(
            25.95 - inset * 2, 16.3 - inset * 2, 1.53 - 0.9 * inset, 1.53 - 0.9 * inset, 1, bow=1.1
        )
        rows.append([face(x + u, blend * _dish(v), v) for u, v in path])
    # Strip quads connect opposite flanks, avoiding a flat n-gon across the hollow.
    points, faces = sweep(rows, False)
    faces.pop()
    # One contour uses 20 vertices per corner and straight run.
    end = len(points) - 80
    for i in range(28):
        faces.append(tuple(end + j % 80 for j in (20 + i, 21 + i, 7 - i, 8 - i)))
    faces.append(tuple(end + i for i in range(8, 21)))
    faces.append(tuple(end + i for i in range(48, 61)))
    _mount(stack, name, x, (points, faces), mat)


def _dots(stack, prefix, x, mat):
    points, faces = [], []
    for side in (-1, 1):
        for j in range(-2, 3):
            u, v = side * 10.15, j * 2.35
            rows = [
                [
                    face(
                        x + u + r * cos(i * tau / 16),
                        _dish(v + r * sin(i * tau / 16)) + d,
                        v + r * sin(i * tau / 16),
                    )
                    for i in range(16)
                ]
                for r, d in [(0.49, -0.10), (0.46, 0.018), (0.375, 0.126), (0.25, 0.205), (0.13, 0.239)]
            ]
            verts, polys = sweep(rows, False)
            faces.extend(tuple(k + len(points) for k in f) for f in polys)
            points.extend(verts)
    _mount(stack, prefix + "Grip", x, (points, faces), mat)


def _triangle(size, radius, depth):
    path = []
    for j in range(3):
        a = pi / 2 + j * tau / 3
        u, v = (size - radius) * cos(a), (size - radius) * sin(a)
        for k in range(9):
            b = a + (k / 8 - 0.5) * tau / 3
            path.append((u + radius * cos(b), v + radius * sin(b) - 1.4))
        u, v = path[-1]
        b = a + tau / 3
        for k in range(1, 16):
            path.append(
                (
                    u + k / 16 * (size - radius) * (cos(b) - cos(a)),
                    v + k / 16 * (size - radius) * (sin(b) - sin(a)),
                )
            )
    return [face(u, _dish(v) + depth, v) for u, v in path]


def _hazard(stack, material):
    ruby = material("SwitchRuby", (0.46, 0.006, 0.003), 0, 0.28)
    p = next(n for n in ruby.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    p.inputs["Coat Weight"].default_value = 0.21
    p.inputs["Emission Color"].default_value = (1, 0.009, 0.002, 1)
    p.inputs["Emission Strength"].default_value = 0.076
    rows = [_triangle(s, r, d) for s, r, d in [(8.03, 1.14, -0.38), (8.03, 1.14, 0.015), (7.94, 1.05, 0.069)]]
    rows.extend(_triangle(7.85 * i / 12, 0.98 * i / 12, 0.09) for i in range(12, 0, -1))
    _mount(stack, "HazardLens", 0, sweep(rows, False), ruby)
    for size, line in [(3.68, 0.49), (2.3, 0.27)]:
        rows = [
            _triangle(s, 0.12, d)
            for s, d in [(size, 0.058), (size, 0.118), (size - line, 0.118), (size - line, 0.058)]
        ]
        _mount(stack, "HazardPrint", 0, sweep(rows, True), stack.white)


def _demister(stack, x):
    rows = [
        [face(x + u, _dish(v) + d, v) for u, v in outline(w, h, r, r, 1)]
        for w, h, r, d in [
            (9.2, 6.1, 0.71, -0.05),
            (9.2, 6.1, 0.71, 0.043),
            (8.18, 5.08, 0.24, 0.043),
            (8.18, 5.08, 0.24, -0.05),
        ]
    ]
    _mount(stack, "DemistIcon", x, sweep(rows, True), stack.white)
    paths = []
    for u in (-2.32, 0, 2.32):
        paths.append([(u + 0.28 * sin(i * pi / 11), -4.39 + i * 0.18) for i in range(34)])
        paths.append([(u - 0.58, 0.95), (u, 1.8), (u + 0.58, 0.95)])
    mesh = stroke(paths, lambda u, v: face(x + u, _dish(v) + 0.065, v), 0.43)
    _mount(stack, "DemistArrows", x, mesh, stack.white)


def build(stack, material):
    mat = material("SwitchGraphite", (0.022, 0.024, 0.027), 0, 0.46)
    p = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    grain(mat, 3400, 0.19, 0.000038, p.inputs["Normal"])
    _rail(stack)
    for label, sign in [("L", -1), ("R", 1)]:
        _button(stack, "SwitchBlank" + label, sign * 85, sign, mat)
    for prefix, x, outer in [("Traction", -45.24, 1), ("Hazard", 0, 0), ("Demist", 45.24, -1)]:
        _button(stack, prefix + "Button", x, outer, mat)
        _dots(stack, prefix, x, mat)
    _hazard(stack, material)
    _demister(stack, 45.24)
    stack.text("Traction", "ESP", -45.24, -386.68, 784.5, 6.25)
    obj = stack.parts[-1]
    matrix = obj.matrix_world.copy()
    for vertex in obj.data.vertices:
        world = matrix @ vertex.co
        u, v = -world.x * 1000, world.z * 1000 - 784.5
        vertex.co = matrix.inverted() @ face(u, _dish(v) + 0.07 + vertex.co.z * 1000, v)
    obj.data.update()
