"""One physical part per option. Geometry stays present in the working file."""


def visible(name, factory=False):
    if "_TyreAlt" in name or name.startswith(("Spacer_", "Aristo_", "AerialShort_")):
        return False
    if name.startswith("Cabin_SeatHeat_"):
        return factory
    if name.startswith("Cabin_SwitchBlank"):
        return not factory
    if name.startswith("Cabin_Wheel"):
        return name.startswith("Cabin_Wheel3")
    if name.startswith(("Cabin_Radio_", "Cabin_Manual_")):
        return not factory
    if name.startswith(("Cabin_Gamma_", "Cabin_Climatronic_")):
        return factory
    return not name.startswith(("Three", "Sport_", "Wing_", "Mesh_", "Six_", "Rack_"))


def console(parts, factory):
    for obj in parts:
        if obj.name.startswith(
            (
                "Cabin_Gamma_",
                "Cabin_Climatronic_",
                "Cabin_Manual_",
                "Cabin_Radio_",
                "Cabin_SeatHeat_",
                "Cabin_SwitchBlank",
            )
        ):
            obj.hide_render = not visible(obj.name, factory)
            obj.hide_set(obj.hide_render)
