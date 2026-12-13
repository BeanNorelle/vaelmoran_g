"""Export a Vaelmoran character blend to a GLB for the game.

    blender -b vaelmoran_female_NNN.blend --python tools/blender/export_glb.py -- OUT.glb

Exports every mesh parented to the armature (hidden ones too: the game shows and
hides garments and body pieces itself), with custom properties as glTF extras
and every action as its own animation. Camera, lights and the Icosphere helper
are left out. Nothing is saved back to the blend.

The blends are saved with the armature in Rest Position. Exporting like that
samples the rest pose for every clip and gives motionless animations, so the
armature is switched to Pose Position first.
"""
import os
import sys

import bpy

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import _common as C  # noqa: E402

out = C.args()[0] if C.args() else None
if not out:
    raise SystemExit("usage: blender -b FILE.blend --python export_glb.py -- OUT.glb")

for o in list(bpy.data.objects):
    if o.type in ("CAMERA", "LIGHT") or o.name == "Icosphere":
        bpy.data.objects.remove(o)
for o in bpy.data.objects:
    o.hide_set(False)
    o.hide_viewport = False
    o.hide_render = False
    o.select_set(True)

arm = C.armature()
print("pose_position was", arm.data.pose_position)
arm.data.pose_position = "POSE"
if arm.animation_data:
    arm.animation_data.action = None
    for t in arm.animation_data.nla_tracks:
        t.mute = False
bpy.context.view_layer.objects.active = arm

bpy.ops.export_scene.gltf(
    filepath=out, export_format="GLB", use_selection=True,
    export_extras=True, export_animation_mode="ACTIONS", export_animations=True,
    export_yup=True, export_apply=False, export_skins=True, export_morph=False)
print("EXPORTED", out, "with", len(bpy.data.actions), "actions")
