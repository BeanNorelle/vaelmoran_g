"""Rig a carried item (bag, pack, pouch on straps) to the torso.

    blender -b IN.blend --python tools/blender/rig_worn_item.py -- OBJECT NEW_NAME OUT.blend [SMOOTH=6] [--dry]

OBJECT is the unrigged mesh as placed on the T-posed body (e.g. a fresh
"tripo_node_..." import); it is renamed NEW_NAME (mesh and material too), baked
into armature space and parented to "Armature" with an Armature modifier.

Weights: vertices near the body (straps) take the nearest body surface's
weights, limited to torso, neck and shoulder bones so arms and legs never pull
on it. Further out (from 1.5 cm, fully by 4.5 cm) they ease into one firm
weight set, the average of the item's vertices touching the back, so the sack
moves as one piece. Then smoothing, seam welding and the top four influences.

The item gets hides_body_parts = "" so the game treats it as a garment. Give
it a catalog item with "model": NEW_NAME to show it while that item is worn.
--dry prints the result without saving.
"""
import os
import sys
from collections import Counter

import bpy

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import _common as C  # noqa: E402

a = [x for x in C.args() if x != "--dry"]
dry = "--dry" in C.args()
if len(a) < 2 or (len(a) < 3 and not dry):
    raise SystemExit("usage: ... rig_worn_item.py -- OBJECT NEW_NAME OUT.blend [SMOOTH] [--dry]")
obj_name, new_name = a[0], a[1]
out = a[2] if len(a) > 2 else None
smooth = int(a[3]) if len(a) > 3 else 6

item = bpy.data.objects[obj_name]
item.name = item.data.name = new_name
for m in item.data.materials:
    if m:
        m.name = new_name
C.rest_pose()
core_bone = lambda k: C.limb(k) == "core"
sampler = C.BodySampler(C.body_parts([C.BODY, "body_hips", "body_thighs_upper", "body_torso", "body_waist", "body_upperarms"]))
sampler.add_tree("core", lambda l: l == "core")

pts = C.bake_into_armature_space(item)
near = [sampler.nearest(p, "core", core_bone) for p in pts]

# One firm weight set for the bulk: the average of the vertices touching the back.
firm, n = {}, 0
for p, (w, d) in zip(pts, near):
    if d < 0.03 and p.y > 0.02:
        for k, x in w.items():
            firm[k] = firm.get(k, 0) + x
        n += 1
s = sum(firm.values()) or 1.0
firm = {k: x / s for k, x in firm.items()}

W = []
for w, d in near:
    t = C.sstep((d - 0.015) / 0.03)
    acc = {k: (1 - t) * x for k, x in w.items()}
    for k, x in firm.items():
        acc[k] = acc.get(k, 0) + t * x
    W.append(acc)
W = [C.top4(w) for w in C.MeshGraph(item.data).smooth(W, smooth)]
C.write_weights(item, W)
item["hides_body_parts"] = ""

print("RIG", new_name, len(item.data.vertices), "verts; firm set",
      {C.short(k): round(x, 2) for k, x in sorted(firm.items(), key=lambda kv: -kv[1])}, "from", n, "contact verts")
print("DOMINANT", Counter(C.short(max(w, key=w.get)) for w in W if w).most_common(8))
if not dry:
    C.save_copy(out)
