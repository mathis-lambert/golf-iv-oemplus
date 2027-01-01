"""Re-render selected views directly from the packed cockpit scene."""

import os
import sys
import bpy

sys.path.insert(0, os.path.abspath("Art"))
import variants
from studio import use_gpu

names = sys.argv[sys.argv.index("--") + 1 :]
bpy.ops.wm.open_mainfile(filepath=os.path.abspath("Art/Habitacle.blend"), load_ui=False, use_scripts=False)
scene = bpy.context.scene
use_gpu(scene)
for name in names:
    scene.camera = scene.objects["Vue · " + ("Conduite" if name == "Origine" else name)]
    scene.render.resolution_x, scene.render.resolution_y = {
        "Cadrans": (2560, 1324),
        "Conduite": (2560, 1440),
        "Origine": (2560, 1440),
        "Commandes": (2560, 840),
    }.get(name, (1920, 992))
    scene.cycles.samples = 48 if name in ("Conduite", "Origine") else 36
    variants.console(scene.objects, name in ("Gamma", "Origine", "Commandes"))
    if name in ("Conduite", "Origine"):
        scene.camera.data.dof.focus_distance = 1.11 if name == "Origine" else 1.01
    scene.render.filepath = os.path.abspath(f"docs/visuels/{name}.jpg")
    bpy.ops.render.render(write_still=True)
