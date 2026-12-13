"""How badly does a rigged mesh stretch in the animations?

    blender -b FILE.blend --python tools/blender/checks/stretch_check.py -- OBJECT [OBJECT ...] [--render OUT_DIR]

For each pose, counts faces whose longest edge is more than 3x (and 6x) its
rest length (ignoring edges under 4 mm). A handful of >3x faces in deep bends
(squat, sit, kick) is normal for clothing; >6x faces show as tears. With
--render it also writes textured front and side Workbench renders per pose.
"""
import math
import os
import sys

import bpy
from mathutils import Vector

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import _common as C  # noqa: E402

raw = C.args()
render_dir = raw[raw.index("--render") + 1] if "--render" in raw else None
names = [x for x in raw if x != "--render" and x != render_dir]
if not names:
    raise SystemExit(__doc__)
sc = bpy.context.scene
arm = C.armature()
arm.data.pose_position = "POSE"
objs = [bpy.data.objects[n] for n in names]
rest = {o: [v.co.copy() for v in o.data.vertices] for o in objs}
poses = [(None, 0), ("walk", 30), ("Run forward", 20), ("Reach overhead", 117), ("slash", 48),
         ("pitch_baseball", 9), ("dance_01", 213), ("Bend both knees", 42), ("sit", 120),
         ("front_kick", 18), ("Climb up a ladder", 87), ("swim", 60), ("picking up item", 60)]
if render_dir:
    os.makedirs(render_dir, exist_ok=True)
    sc.view_settings.view_transform = "Standard"
    for o in sc.objects:
        if o.type == "MESH":
            o.hide_render = o.hide_get() or o.name == "Icosphere"
    for o in objs:
        o.hide_render = False
    sc.render.engine = "BLENDER_WORKBENCH"
    sc.display.shading.light = "STUDIO"
    sc.display.shading.color_type = "TEXTURE"
    sc.render.resolution_x, sc.render.resolution_y = 300, 460
    cam = bpy.data.objects["Camera"]
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = 1.05
    sc.camera = cam
for i, (key, frame) in enumerate(poses):
    if C.select_action(arm, key) is None and key is not None:
        continue
    sc.frame_set(frame)
    dg = bpy.context.evaluated_depsgraph_get()
    line = []
    for o in objs:
        posed = [v.co.copy() for v in o.evaluated_get(dg).to_mesh().vertices]
        r = rest[o]
        n3 = n6 = 0
        for p in o.data.polygons:
            vs = p.vertices
            r0 = max((r[vs[k]] - r[vs[k - 1]]).length for k in range(len(vs)))
            r1 = max((posed[vs[k]] - posed[vs[k - 1]]).length for k in range(len(vs)))
            n3 += r1 > 0.004 and r1 > r0 * 3
            n6 += r1 > 0.004 and r1 > r0 * 6
        o.evaluated_get(dg).to_mesh_clear()
        line.append(f"{o.name[:18]} >3x {n3:4d} >6x {n6:3d}")
    print(f"STRETCH {str(key)[:16]:16s}", " | ".join(line))
    if render_dir:
        c = arm.matrix_world @ arm.pose.bones["mixamorig:Hips"].head
        for v, (d, rz) in enumerate((((0, -3, 0), 0), ((3, 0, 0), 90))):
            cam.location = Vector((c.x, c.y, 0.5)) + Vector(d)
            cam.rotation_euler = (math.radians(90), 0, math.radians(rz))
            sc.render.filepath = os.path.join(render_dir, f"pose{i:02d}_{v}.png")
            bpy.ops.render.render(write_still=True)
