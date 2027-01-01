import os, sys, glob, bpy
from mathutils import Vector, Matrix

args = sys.argv[sys.argv.index("--") + 1 :]
bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene


def model(prefix):
    bpy.ops.import_scene.gltf(filepath=os.path.abspath(glob.glob("Art/" + prefix + "*.glb")[0]))
    objects = [o for o in bpy.context.selected_objects if o.type == "MESH"]
    for o in objects:
        mat = o.matrix_world.copy()
        o.parent = None
        o.data = o.data.copy()
        o.data.transform(mat)
        o.matrix_world = Matrix.Identity(4)
    bpy.context.view_layer.update()
    return objects


def bounds(objects):
    points = [o.matrix_world @ Vector(p) for o in objects for p in o.bound_box]
    return Vector(map(min, zip(*points))), Vector(map(max, zip(*points)))


def place(objects, width, rotation=0, offset=(0, 0, 0)):
    lo, hi = bounds(objects)
    factor = width / (hi.y - lo.y)
    mat = (
        Matrix.Translation(offset)
        @ Matrix.Rotation(rotation, 4, "Z")
        @ Matrix.Scale(factor, 4)
        @ Matrix.Translation((-(lo.x + hi.x) / 2, -(lo.y + hi.y) / 2, -lo.z))
    )
    for o in objects:
        o.data.transform(mat)
    bpy.context.view_layer.update()


car = model("817")
place(car, 4.14)
for o in car:
    print("PART", o.name, [round(n, 2) for n in (sum(bounds([o]), Vector()) / 2)])


def material(name, col, metal=0, rough=0.45):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    configure(m, col, metal, rough)
    return m


def configure(m, col, metal, rough):
    p = next(x for x in m.node_tree.nodes if x.type == "BSDF_PRINCIPLED")
    for key, val in [("Base Color", (*col, 1)), ("Roughness", rough), ("Metallic", metal)]:
        i = p.inputs[key]
        for l in list(i.links):
            m.node_tree.links.remove(l)
        i.default_value = val
    return p


for m in bpy.data.materials:
    if m.name.startswith("Paint"):
        p = configure(m, (0.014, 0.042, 0.098), 0.72, 0.21)
        p.inputs["Coat Weight"].default_value = 0.65
        p.inputs["Coat Roughness"].default_value = 0.10
    if m.name.startswith("License"):
        configure(m, (0.015, 0.016, 0.018), 0.25, 0.4)


def box(name, loc, dimensions, m, bevel=0.015):
    x, y, z = [d * 0.5 for d in dimensions]
    mesh = bpy.data.meshes.new(name + "Surface")
    mesh.from_pydata(
        [(-x, -y, -z), (x, -y, -z), (x, y, -z), (-x, y, -z), (-x, -y, z), (x, -y, z), (x, y, z), (-x, y, z)],
        [],
        [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)],
    )
    mesh.update()
    o = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(o)
    o.location = loc
    o.data.materials.append(m)
    if bevel:
        mod = o.modifiers.new("Edges", "BEVEL")
        mod.width = bevel
        mod.segments = 3
    return o


def light(pos, energy, col, w, h, target=(0, 0, 0.7)):
    bpy.ops.object.light_add(type="AREA", location=pos)
    o = bpy.context.object
    o.data.energy = energy
    o.data.shape = "RECTANGLE"
    o.data.size = w
    o.data.size_y = h
    o.data.color = col
    o.rotation_euler = (Vector(target) - o.location).to_track_quat("-Z", "Y").to_euler()


sys.path.insert(0, os.path.abspath("Art"))
import components, variants, articulation

car = components.build(car, material, box)
bpy.context.view_layer.update()
import finishes

if os.path.exists("Art/cabin.py") and "integrate" in args:
    import interior

    for o in car[:]:
        if o.name.startswith("Cube.065"):
            car.remove(o)
            bpy.data.objects.remove(o, do_unlink=True)
    car.extend(interior.build(material, box))
if os.path.exists("Art/lighting_parts.py") and "integrate" in args:
    import lighting_parts

    car.extend(lighting_parts.build(car, material, box))
bpy.context.view_layer.update()
articulation.split_pairs(car)
import shell_mesh

shell_mesh.rebuild(car)
import door_jambs

car.extend(door_jambs.build(car, material))
articulation.map_uv(car)
bpy.context.view_layer.update()
out = os.path.abspath("Sources/GolfApp/Resources")
if "export" in args:
    bpy.ops.object.select_all(action="DESELECT")
    for o in car:
        o.select_set(True)
    bpy.ops.wm.usd_export(filepath=out + "/Golf.usdz", selected_objects_only=True, export_materials=True)
for o in car:
    o.hide_render = not variants.visible(o.name)
    o.hide_set(o.hide_render)
finishes.tune(list(bpy.data.materials), configure)
import studio

studio.stage(sc, material, args)
import atelier

if "wire" in args:
    import filament

    filament.materials(material)
else:
    atelier.build(material, box, studio.load, model, place)
studio.render(sc, car, out, args)
