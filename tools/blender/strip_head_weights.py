"""Stop garments being pulled by head turns.

    blender -b IN.blend --python tools/blender/strip_head_weights.py -- OUT.blend GARMENT [GARMENT ...] [neck=0.5] [smooth=4]

Collars weighted from the nearest body surface often pick up her hair, which
follows the Head bone, so looking around drags the collar toward her face.
Every garment vertex with Head/Eye weight is re-weighted from the body with
head and hair triangles left out; then Head/Eye weights are removed, the Neck
weight is kept at `neck` strength (the rest moves to Spine2), and the area
around the change (plus three rings) is smoothed and seam-welded.
"""
import os
import sys

import bpy

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import _common as C  # noqa: E402

raw = C.args()
opts = dict(x.split("=", 1) for x in raw if x.startswith(("neck=", "smooth=")))
names = [x for x in raw[1:] if not x.startswith(("neck=", "smooth="))]
if not raw or not names:
    raise SystemExit("usage: ... strip_head_weights.py -- OUT.blend GARMENT [GARMENT ...] [neck=0.5] [smooth=4]")
out = raw[0]
NECK_KEEP = float(opts.get("neck", 0.5))
SMOOTH = int(opts.get("smooth", 4))


def is_head(bone):
    return C.short(bone).startswith(("Head", "LeftEye", "RightEye"))


def head_heavy(s, tri):
    """Triangles mostly weighted to the head: face and hair."""
    return sum(sum(x for k, x in s.vw[i].items() if is_head(k)) for i in tri) / 3 >= 0.3


C.rest_pose()
sampler = C.BodySampler(skip_triangle=head_heavy)
for name in names:
    g = bpy.data.objects[name]
    me = g.data
    mw = g.matrix_world
    groups = {x.index: x.name for x in g.vertex_groups}
    W = [{groups[x.group]: x.weight for x in v.groups if x.weight > 0} for v in me.vertices]
    bad = [i for i, w in enumerate(W) if any(is_head(k) for k in w)]
    for i in bad:
        W[i] = sampler.nearest(sampler.ainv @ (mw @ me.vertices[i].co), keep_bone=lambda k: not is_head(k))[0]
    for w in W:
        for k in [k for k in w if is_head(k)]:
            del w[k]
        neck = w.get("mixamorig:Neck", 0)
        if neck:
            w["mixamorig:Neck"] = neck * NECK_KEEP
            w["mixamorig:Spine2"] = w.get("mixamorig:Spine2", 0) + neck * (1 - NECK_KEEP)
    graph = C.MeshGraph(me)
    region = set(bad) | {i for i, w in enumerate(W) if "mixamorig:Neck" in w}
    for _ in range(3):
        region |= {j for i in list(region) for j in graph.nb[i]}
    W = graph.smooth(W, SMOOTH, only=region)
    C.write_weights(g, {i: C.top4(W[i]) for i in region}, replace_all=False)
    left = sum(1 for v in me.vertices for x in v.groups if is_head(g.vertex_groups[x.group].name) and x.weight > 0)
    print("NOHEAD", name, "re-weighted", len(bad), "smoothed", len(region), "head weights left", left)
C.save_copy(out)
