"""Shorten shoes that run too far past the foot, without touching the fit.

    blender -b IN.blend --python tools/blender/fit_shoes.py -- OUT.blend [SHOES=traveling_shoes_01] [TOE=0.006] [HEEL=0.003] [--dry]

For each foot, only the parts of the shoe beyond the bare foot's front and back
are pulled in, so TOE metres remain in front of the toes and HEEL behind the
heel. The shell around the foot, the width and the height are unchanged, so
nothing new can poke through (scaling the whole shoe pushed heels and sides
through). Works in the rest pose; weights are untouched. A real shoe is about
5-8% longer than the foot; the defaults give about 6%.
"""
import os
import sys

import bpy

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import _common as C  # noqa: E402

a = [x for x in C.args() if x != "--dry"]
dry = "--dry" in C.args()
a = a + ["", "traveling_shoes_01", "0.006", "0.003"][len(a):]
out, shoes_name, toe, heel = a[0], a[1], float(a[2]), float(a[3])
if not out and not dry:
    raise SystemExit("usage: ... fit_shoes.py -- OUT.blend [SHOES] [TOE] [HEEL] [--dry]")

arm = C.armature()
saved = arm.data.pose_position
C.rest_pose()
shoe = bpy.data.objects[shoes_name]
me = shoe.data
M = shoe.matrix_world
Mi = M.inverted()
body = []
for o in C.body_parts([C.BODY, "body_shins"]):
    body += [o.matrix_world @ v.co for v in o.data.vertices]


def bone_head(n):
    return arm.matrix_world @ arm.data.bones[n].head_local


for side in ("Left", "Right"):
    ankle, toe_end = bone_head(f"mixamorig:{side}Foot"), bone_head(f"mixamorig:{side}Toe_End")
    fwd = 1 if toe_end.y > ankle.y else -1
    foot = [v for v in body if v.z < ankle.z + 0.01 and v.x * ankle.x > 0 and abs(v.x - ankle.x) < 0.08]
    front, back = max(v.y * fwd for v in foot), min(v.y * fwd for v in foot)
    verts = {i: M @ me.vertices[i].co for i in range(len(me.vertices)) if (M @ me.vertices[i].co).x * ankle.x > 0}
    s_front, s_back = max(w.y * fwd for w in verts.values()), min(w.y * fwd for w in verts.values())
    c_front = min(1.0, toe / max(s_front - front, 1e-6))
    c_back = min(1.0, heel / max(back - s_back, 1e-6))
    for i, w in verts.items():
        u = w.y * fwd
        if u > front:
            u = front + (u - front) * c_front
        elif u < back:
            u = back - (back - u) * c_back
        w = w.copy()
        w.y = u * fwd
        me.vertices[i].co = Mi @ w
    new_len = (front - back) + min(toe, s_front - front) + min(heel, back - s_back)
    print(f"SIDE {side}: foot {(front - back) * 100:.2f} cm, toe room {(s_front - front) * 100:.2f}, "
          f"heel room {(back - s_back) * 100:.2f}; shoe {(s_front - s_back) * 100:.2f} -> {new_len * 100:.2f} cm "
          f"({new_len / (front - back) * 100 - 100:+.0f}% vs foot)")
me.update()
arm.data.pose_position = saved
if not dry:
    C.save_copy(out)
