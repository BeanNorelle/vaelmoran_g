"""How much skin shows through a garment? Compare two versions.

    blender -b FILE.blend --python tools/blender/checks/skin_through.py -- OUT_DIR GARMENT [BODY_PIECES] [TAG]

Renders the garment white and the body (vaelmoran_female plus BODY_PIECES,
comma list, default body_shins,body_thighs_lower) flat red, from four sides in
11 poses, framed on the feet and lower legs, and counts red pixels in the
lower part of each frame. Run it on the old and the new version with
different TAGs and compare the totals: a rise means skin now pokes through.
Made for shoes; move the camera (CAM_Z, ORTHO below) for other garments.
"""
import math
import os
import sys

import bpy
from mathutils import Vector

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import _common as C  # noqa: E402

a = C.args(["", "", "body_shins,body_thighs_lower", "run"])
if not a[0] or not a[1]:
    raise SystemExit(__doc__)
out, garment, pieces, tag = a[0], a[1], a[2].split(","), a[3]
CAM_Z, ORTHO = 0.08, 0.42
os.makedirs(out, exist_ok=True)
sc = bpy.context.scene
arm = C.armature()
arm.data.pose_position = "POSE"
keep = {C.BODY, garment, *pieces}
for o in sc.objects:
    if o.type == "MESH":
        o.hide_render = o.name not in keep
        o.color = (1, 1, 1, 1) if o.name == garment else (1, 0, 0, 1)
sc.render.engine = "BLENDER_WORKBENCH"
sc.display.shading.light = "FLAT"
sc.display.shading.color_type = "OBJECT"
sc.view_settings.view_transform = "Standard"
sc.world.color = (0, 0, 0)
sc.render.resolution_x, sc.render.resolution_y = 400, 240
cam = bpy.data.objects["Camera"]
cam.data.type = "ORTHO"
cam.data.ortho_scale = ORTHO
sc.camera = cam
poses = [(None, 0), ("walk", 0), ("walk", 14), ("walk", 28), ("run", 0), ("run", 8), ("run", 15),
         ("a relax idle", 60), ("wait", 60), ("sit", 120), ("Bend both knees", 42)]
total = 0
for i, (key, frame) in enumerate(poses):
    if C.select_action(arm, key) is None and key is not None:
        continue
    sc.frame_set(frame)
    h = arm.matrix_world @ arm.pose.bones["mixamorig:Hips"].head
    for v, (d, rz) in enumerate((((0, -3, 0), 0), ((3, 0, 0), 90), ((0, 3, 0), 180), ((-3, 0, 0), 270))):
        cam.location = Vector((h.x, h.y, CAM_Z)) + Vector(d)
        cam.rotation_euler = (math.radians(90), 0, math.radians(rz))
        path = os.path.join(out, f"{tag}_{i:02d}_{v}.png")
        sc.render.filepath = path
        bpy.ops.render.render(write_still=True)
        img = bpy.data.images.load(path, check_existing=False)
        w, hgt = img.size
        px = img.pixels[:]
        bpy.data.images.remove(img)
        rows = int(hgt * 0.55)  # Blender images start at the bottom row
        total += sum(1 for j in range(0, rows * w * 4, 4) if px[j] > 0.6 and px[j + 1] < 0.3 and px[j + 2] < 0.3)
print("SKIN", tag, "red px below the ankle line", total)
