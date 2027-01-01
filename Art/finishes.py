"""Light transport for lacquer, glazing and weathered polymer surfaces."""


def grain(m, pitch, amount, distance, socket):
    nodes = m.node_tree.nodes
    links = m.node_tree.links
    pos = nodes.new("ShaderNodeTexCoord")
    tex = nodes.new("ShaderNodeTexNoise")
    tex.inputs["Scale"].default_value = pitch
    tex.inputs["Detail"].default_value = 2.2
    bump = nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = amount
    bump.inputs["Distance"].default_value = distance
    links.new(pos.outputs["Object"], tex.inputs["Vector"])
    links.new(tex.outputs["Fac"], bump.inputs["Height"])
    links.new(bump.outputs["Normal"], socket)


def tune(materials, configure):
    for m in materials:
        if not m.node_tree:
            continue
        if m.name in ("Paint2", "MirrorCap"):
            p = configure(m, (0.012, 0.035, 0.062), 0.65, 0.255)
            p.inputs["Coat Weight"].default_value = 1
            p.inputs["Coat Roughness"].default_value = 0.092
            p.inputs["Coat IOR"].default_value = 1.52
            grain(m, 575, 0.115, 0.00009, p.inputs["Normal"])
            grain(m, 148, 0.072, 0.000038, p.inputs["Coat Normal"])
        if m.name in ("Glass", "GlassTinted", "GlassHeadlight"):
            tint = {
                "Glass": (0.913, 0.956, 0.940),
                "GlassTinted": (0.795, 0.863, 0.825),
                "GlassHeadlight": (0.978, 0.982, 0.993),
            }
            p = configure(m, tint[m.name], 0, 0.022)
            p.inputs["Transmission Weight"].default_value = 1
            p.inputs["IOR"].default_value = 1.47
            p.inputs["Alpha"].default_value = 1
            if m.name != "GlassHeadlight":
                # A second interface on the windshield restores the view through the glass.
                p.inputs["IOR"].default_value = 1.47
        if m.name in ("Rubber", "Black", "Trim", "FrontBumper", "PlasticBlack", "TyreSurface", "Seat"):
            rgb = 0.013 if m.name in ("TyreSurface", "Seat") else 0.007
            p = configure(m, (rgb, rgb * 1.03, rgb * 1.06), 0, 0.55 if m.name != "Trim" else 0.42)
            grain(m, 440, 0.30, 0.00026, p.inputs["Normal"])
        if m.name in ("AerialABS", "AerialJacket", "AerialEPDM", "WingMirror_SatinBlack"):
            p = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
            grain(m, 1900, 0.28, 0.000085, p.inputs["Normal"])
        if m.name == "Chrome":
            configure(m, (0.69, 0.75, 0.77), 1, 0.13)
        if m.name == "BrakeCaliber":
            configure(m, (0.055, 0.052, 0.044), 0.7, 0.45)
        if m.name == "Satin":
            p = configure(m, (0.42, 0.447, 0.462), 0.75, 0.28)
            p.inputs["Coat Weight"].default_value = 0.62
            p.inputs["Coat Roughness"].default_value = 0.17
        if m.name == "GlassTaillightAmber":
            p = configure(m, (0.046, 0.044, 0.043), 0.02, 0.1)
            p.inputs["Alpha"].default_value = 0.76
        if m.name == "GlassTaillight":
            p = configure(m, (0.21, 0.002, 0.004), 0.11, 0.115)
            p.inputs["Alpha"].default_value = 0.65
            p.inputs["Coat Weight"].default_value = 1
