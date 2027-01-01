"""Model and lighting controls, treated identically by Cycles and the native viewer."""

import bpy

import headlamps
import taillamps


def _principled(m):
    return next(node for node in m.node_tree.nodes if node.type == "BSDF_PRINCIPLED")


class Optics:
    def __init__(self, material):
        def lens(name, color, alpha, rough=0.046, transmission=0.35):
            # Alpha carries the same apparent attenuation into the USD preview.
            m = material("Optic" + name, color, 0.03, rough)
            p = _principled(m)
            p.inputs["Alpha"].default_value = alpha
            p.inputs["IOR"].default_value = 1.49
            p.inputs["Transmission Weight"].default_value = transmission
            p.inputs["Coat Weight"].default_value = 0.7
            p.inputs["Coat Roughness"].default_value = 0.035
            return m

        self.clear = lens("Clear", (0.984, 0.987, 0.992), 1, 0.023, 1)
        # Matched front/back surfaces can carry a full dielectric BSDF in Cycles.
        p = _principled(self.clear)
        p.inputs["Coat Weight"].default_value = 0
        self.red = lens("Ruby", (0.185, 0.0007, 0.002), 0.34)
        self.smoke = lens("Smoke", (0.025, 0.025, 0.025), 0.41, 0.039, 0.19)
        self.glass = lens("BulbGlass", (0.09, 0.11, 0.14), 0.23)
        self.amber = lens("PrismAmber", (0.94, 0.189, 0.003), 0.5)
        self.ruby_prism = lens("PrismRuby", (0.226, 0.001, 0.005), 0.67, 0.092, 0.09)
        self.smoke_prism = lens("PrismSmoke", (0.034, 0.033, 0.036), 0.68, 0.106, 0.12)
        self.clear_prism = lens("PrismClear", (0.149, 0.154, 0.158), 0.49, 0.08, 0.23)
        self.rubber = material("OpticRubber", (0.006, 0.007, 0.008), 0, 0.39)
        self.edge = material("OpticGlazedLip", (0.095, 0.0015, 0.003), 0.23, 0.11)
        self.silver = material("OpticSilver", (0.9, 0.91, 0.92), 0.97, 0.086)
        self.polished = material("OpticBezel", (0.78, 0.80, 0.85), 0.97, 0.103)
        self.satin = material("OpticShield", (0.55, 0.55, 0.565), 0.91, 0.155)
        self.metal = material("OpticMetal", (0.25, 0.24, 0.21), 0.93, 0.20)
        self.tungsten = material("OpticTungsten", (0.30, 0.20, 0.09), 0.86, 0.32)
        self.turn = material("OpticTurn", (0.20, 0.071, 0.011), 0.75, 0.25)
        self.ruby = material("OpticRed", (0.41, 0.002, 0.003), 0.56, 0.19)


def clear_cradle(obj):
    """Set back the hidden radiator surround behind the deep H1 reflectors."""
    inv = obj.matrix_world.inverted()
    for vertex in obj.data.vertices:
        p = obj.matrix_world @ vertex.co
        # Translate the entire shroud. Clamping the front vertices to
        # a plane would collapse the side faces and the rolled upper edge.
        p.y += 0.163
        vertex.co = inv @ p
    obj.data.update()


def build(parts, material, box):
    m = Optics(material)
    extras = []
    for obj in parts[:]:
        if obj.name.startswith("Underbody.006_BlackGloss"):
            clear_cradle(obj)
        elif obj.name.startswith(("Headlight_glass", "FrontWing.011_Glass", "Headlight_inner", "TailLightInner")):
            parts.remove(obj)
            bpy.data.objects.remove(obj, do_unlink=True)
    for side in (1, -1):
        extras.extend(headlamps.headlight(side, m))
        extras.extend(headlamps.repeater(side, m))
        extras.extend(taillamps.tail(side, m))
    extras.extend(taillamps.third_stop(m))
    return extras


def _distribution(obj):
    """Irradiance approximation over each bowl, in lamp coordinates (no image plane)."""
    from math import exp

    data = obj.data
    field = data.attributes.new("lamp_response", "FLOAT", "POINT")
    axes = (1, 2) if "Repeater" in obj.name else (0, 2)
    lo, hi = [(min(q[i] for q in obj.bound_box), max(q[i] for q in obj.bound_box)) for i in axes]

    def coord(a, bounds):
        return 2 * (a - bounds[0]) / (bounds[1] - bounds[0]) - 1

    for v in data.vertices:
        x = coord(v.co[axes[0]], lo)
        y = coord(v.co[axes[1]], hi)
        # Light on a rear prism peaks over the bulb. The moulded strip extends
        # beyond the bowl, around the quarter panel.
        if obj.name.startswith("OpticBack") and obj.name.endswith("PrismCover"):
            if "Reverse" not in obj.name:
                side = 1 if obj.name.startswith("OpticBackL") else -1
                x = (x + side * (0.49 if "Low" in obj.name else 0.27)) * 1.5
        r2 = x * x + y * y
        # Peaks follow individual facets. The centre of a real bowl is neither
        # perfectly smooth nor uniformly bright when viewed at an oblique angle.
        field.data[v.index].value = 0.012 + (1.45 + 0.53 * abs(v.normal.z)) * exp(-3.2 * r2)
    tree = data.materials[0].node_tree
    factor = tree.nodes.new("ShaderNodeAttribute")
    factor.attribute_name = "lamp_response"
    multiply = tree.nodes.new("ShaderNodeMath")
    multiply.operation = "MULTIPLY"
    multiply.name = "Intensity"
    p = _principled(data.materials[0])
    tree.links.new(factor.outputs["Fac"], multiply.inputs[0])
    tree.links.new(multiply.outputs[0], p.inputs["Emission Strength"])


_DIFFUSERS = {
    "StopPrismCover": "Brake",
    "IndicatorPrismCover": "RearIndicator",
    "RunningPrismCover": "Tail",
    "LowPrismCover": "RearFog",
    "ReversePrismCover": "Reverse",
    "FrontIndicatorPrismCover": "FrontIndicator",
    "FogPrismCover": "Fog",
    "RepeaterPrismCover": "Repeater",
}


def set_lights(parts, active):
    """Switch any subset on for a Cycles study, without touching shared materials."""
    channels = {
        o.name.removesuffix("_Bulb") for o in parts if o.name.startswith("Optic") and o.name.endswith("_Bulb")
    }
    if set(active) - channels:
        raise ValueError(f"Unknown lamp(s): {set(active) - channels}")
    for obj in parts:
        name = obj.name.removesuffix("_Bulb")
        block, _, tag = name.partition("_")
        diffuser = tag in _DIFFUSERS
        if diffuser:
            name = block + "_" + _DIFFUSERS[tag]
        if name not in channels:
            continue
        if name not in active and not obj.get("lamp_material"):
            continue
        bulb = obj.name.endswith("_Bulb")
        radial = not bulb and not name.startswith("OpticCentre")
        if not obj.get("lamp_material"):
            obj.data.materials[0] = obj.data.materials[0].copy()
            obj["lamp_material"] = True
            if radial:
                _distribution(obj)
        p = _principled(obj.data.materials[0])
        if name.endswith(("Brake", "Tail", "RearFog")):
            color = (1, 0.008, 0.001)
        elif name.endswith(("Indicator", "Repeater")):
            color = (1, 0.24, 0.003)
        else:
            color = (1, 0.84, 0.59)
        power = 68 if bulb else 5
        if name.startswith("OpticFront") and not bulb:
            power *= 0.54
        if diffuser:
            power *= 0.17
        if name.startswith("OpticCentre"):
            power = 7 if bulb else 0.65
        if name.endswith(("Tail", "Position")):
            power *= 0.32
        p.inputs["Emission Color"].default_value = (*color, 1)
        strength = p.inputs["Emission Strength"]
        if radial:
            strength = obj.data.materials[0].node_tree.nodes["Intensity"].inputs[1]
        strength.default_value = power if name in active else 0
