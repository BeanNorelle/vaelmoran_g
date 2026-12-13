"""Does hiding body pieces open holes? Render test across poses and views.

    blender -b FILE.blend --python tools/blender/checks/hole_test.py -- OUT_DIR PIECES SHOW [ZOFF=0] [SCALE=1.1]

PIECES: comma list of body pieces to test hiding (e.g. body_torso,body_waist).
SHOW:   comma list of the other meshes worn during the test (body, garments).

For 12 poses x 5 views it renders once with PIECES shown (red) and once hidden,
on a green background. A hole is a pixel that was body or garment but turns
green when the pieces are hidden: you can see through her. Red pixels in the
first render are the pieces poking through clothing. Prints counts per pose
and a total; aim for 0 holes. ZOFF raises the camera target from the hips;
SCALE is the orthographic frame size in metres.
"""
import math
import os
import sys

import bpy
from mathutils import Vector

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import _common as C  # noqa: E402

a = C.args(["", "", "", "0", "1.1"])
if not a[0] or not a[1]:
    raise SystemExit(__doc__)
out, pieces_n, show_n, zoff, scale = a[0], a[1].split(","), [x for x in a[2].split(",") if x], float(a[3]), float(a[4])
os.makedirs(out, exist_ok=True)
sc = bpy.context.scene
sc.view_settings.view_transform = "Standard"
sc.view_settings.look = "None"
arm = C.armature()
arm.data.pose_position = "POSE"
pieces = [bpy.data.objects[n] for n in pieces_n]
show = set(pieces) | {bpy.data.objects[n] for n in show_n}
for o in sc.objects:
    if o.type == "MESH":
        o.hide_render = o not in show
sc.render.engine = "BLENDER_WORKBENCH"
sc.display.shading.light = "FLAT"
sc.display.shading.color_type = "OBJECT"
sc.display.shading.background_type = "VIEWPORT"
sc.display.shading.background_color = (0, 1, 0)
for o in show:
    o.color = (0.5, 0.5, 0.5, 1)
for o in pieces:
    o.color = (1, 0, 0, 1)
sc.render.resolution_x = sc.render.resolution_y = 320
cam = bpy.data.objects["Camera"]
cam.data.type = "ORTHO"
cam.data.ortho_scale = scale
sc.camera = cam
views = [((0, -3, 0), (90, 0, 0)), ((3, 0, 0), (90, 0, 90)), ((0, 3, 0), (90, 0, 180)),
         ((-3, 0, 0), (90, 0, -90)), ((0, -2.2, 2.2), (45, 0, 0))]
poses = [(None, 0), ("walk", 30), ("Reach overhead", 117), ("Climb up a ladder", 87), ("slash", 48),
         ("pitch_baseball", 9), ("dance_01", 213), ("defeat_02", 99), ("Bend both knees", 42),
         ("Run forward", 20), ("sit", 120), ("front_kick", 18)]


def render(path):
    sc.render.filepath = path
    bpy.ops.render.render(write_still=True)
    img = bpy.data.images.load(path, check_existing=False)
    px = list(img.pixels[:])
    bpy.data.images.remove(img)
    return px


total_holes = total_red = 0
for key, frame in poses:
    if key is not None and C.select_action(arm, key) is None:
        print("HOLES no action", key)
        continue
    if key is None:
        C.select_action(arm, None)
    sc.frame_set(frame)
    c = arm.matrix_world @ arm.pose.bones["mixamorig:Hips"].head
    holes = red = 0
    for vi, (d, r) in enumerate(views):
        cam.location = Vector((c.x, c.y, c.z + zoff)) + Vector(d)
        cam.rotation_euler = tuple(math.radians(x) for x in r)
        for o in pieces:
            o.hide_render = False
        shown = render(os.path.join(out, f"{pieces_n[0]}_{str(key)[:4]}_{vi}_a.png"))
        for o in pieces:
            o.hide_render = True
        hidden = render(os.path.join(out, f"{pieces_n[0]}_{str(key)[:4]}_{vi}_b.png"))
        for i in range(0, len(shown), 4):
            if shown[i] > 0.8 and shown[i + 1] < 0.2:
                red += 1
            if shown[i + 1] < 0.8 and hidden[i] < 0.1 and hidden[i + 1] > 0.9 and hidden[i + 2] < 0.1:
                holes += 1
    total_holes += holes
    total_red += red
    print(f"HOLES {str(key)[:16]:16s} hole px {holes:5d}   piece px visible {red:5d}")
print("HOLES TOTAL", total_holes, "piece px visible", total_red)
