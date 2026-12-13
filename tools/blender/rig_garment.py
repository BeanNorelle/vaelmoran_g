"""Rig garments (tunics, shirts, trousers, shoes) to the Vaelmoran body.

    blender -b IN.blend --python tools/blender/rig_garment.py -- OUT.blend SPEC [SPEC ...] [smooth=6] [legw=0.7] [--arms-down]

SPEC is OBJECT[=NEW_NAME][:shoes]. For example, a fresh import of a tunic and
shoes:

    ... -- OUT.blend "tripo_node_36f8...=traveling_tunic_02" "tripo_node_ab12...=traveling_shoes_01:shoes"

The garment must sit on the body as it is in the blend's rest (T) pose. With
--arms-down it may instead be modelled with lowered arms: the rig's arms are
first aimed into the garment's sleeve cuffs (wrist bands between 0.5 and 0.62 m
up), weights are taken in that pose, and the garment is then un-posed back to
the T-pose by inverse skinning.

How each vertex is weighted:
  * shoes: the nearest surface of that side's leg;
  * sleeves (within 6 cm of an arm bone, and closer to the arm than to the
    torso): the nearest surface of that arm. Loose pieces (sash ends, pouches)
    go by majority, so a pouch at the hip never follows a hand;
  * leg cuffs (pieces entirely below 34 cm): that side's leg;
  * everything else: the nearest body surface; below the waist each side
    follows its own thigh like trousers, blending to Hips and both thighs only
    along the centre line (legw sets how much a skirt follows the thighs).
Then smoothing, seam welding, the top four influences per vertex. Set the
garment's hides_body_parts afterwards (see README).
"""
import os
import sys
from collections import Counter

import bmesh
import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import _common as C  # noqa: E402

raw = C.args()
if len(raw) < 2:
    raise SystemExit("usage: ... rig_garment.py -- OUT.blend SPEC [SPEC ...] [smooth=N] [legw=X] [--arms-down]")
out = raw[0]
opts = dict(x.split("=", 1) for x in raw[1:] if x.startswith(("smooth=", "legw=")))
SMOOTH = int(opts.get("smooth", 6))
LEGW = float(opts.get("legw", 0.7))
ARMS_DOWN = "--arms-down" in raw
specs = []
for s in raw[1:]:
    if s.startswith(("smooth=", "legw=", "--")):
        continue
    kind = "shoes" if s.endswith(":shoes") else "garment"
    s = s[:-len(":shoes")] if kind == "shoes" else s
    old, _, new = s.partition("=")
    obj = bpy.data.objects[old]
    if new:
        obj.name = obj.data.name = new
    specs.append((obj, kind))

arm = C.armature()
AW = arm.matrix_world
ainv = AW.inverted()
P = arm.pose.bones


def ph(n):
    return P["mixamorig:" + n].head.copy()


def seg(p, a, b):
    ab = b - a
    t = (p - a).dot(ab) / ab.dot(ab)
    return (p - (a + ab * max(0.0, min(1.0, t)))).length, t


# ---- optional: aim the arms into a garment's cuffs ------------------------
def cuff_centres(obj):
    """Centres of the wrist-band pieces of a garment modelled arms-down."""
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bm.verts.ensure_lookup_table()
    co = [ainv @ (obj.matrix_world @ v.co) for v in bm.verts]
    found = {}
    _isl, comps = C.islands(obj.data)
    for comp in comps:
        ps = [co[i] for i in comp]
        if len(comp) > 250 and all(0.5 < p.z < 0.62 for p in ps) and min(abs(p.x) for p in ps) > 0.11:
            c = sum(ps, Vector()) / len(ps)
            found["Left" if c.x > 0 else "Right"] = c
    bm.free()
    return found


def aim(bone, target):
    pb = P[bone]
    bpy.context.view_layer.update()
    m = pb.matrix.copy()
    head = m.translation.copy()
    cur = (m.to_3x3() @ Vector((0, 1, 0))).normalized()
    q = cur.rotation_difference((target - head).normalized())
    pb.matrix = Matrix.Translation(head) @ q.to_matrix().to_4x4() @ Matrix.Translation(-head) @ m
    bpy.context.view_layer.update()


arm.data.pose_position = "POSE"
if arm.animation_data:
    arm.animation_data.action = None
    for t in arm.animation_data.nla_tracks:
        t.mute = True
for pb in P:
    pb.matrix_basis.identity()
bpy.context.view_layer.update()
if ARMS_DOWN:
    garments = [o for o, k in specs if k == "garment"]
    if not garments:
        raise SystemExit("--arms-down needs a garment with sleeves")
    for side, c in cuff_centres(garments[0]).items():
        aim(f"mixamorig:{side}Arm", c)
        aim(f"mixamorig:{side}ForeArm", c + (c - P[f"mixamorig:{side}Arm"].head).normalized() * 0.2)
    print("Arms aimed into the cuffs")

# ---- body surface in this pose -------------------------------------------
sampler = C.BodySampler(C.body_parts([C.BODY, "body_hips", "body_thighs_upper", "body_thighs_lower",
                                      "body_shins", "body_torso", "body_waist"]))
for key in ("Left_arm", "Right_arm", "Left_leg", "Right_leg", "core"):
    sampler.add_tree(key, lambda l, key=key: l == key)
for side in ("Left", "Right"):
    sampler.add_tree(side + "_lower", lambda l, side=side: l in ("core", side + "_leg"))


def nearest(p, key):
    return sampler.nearest(p, key)[0]


def rig(obj, kind):
    me = obj.data
    mw = obj.matrix_world.copy()
    pts = [ainv @ (mw @ v.co) for v in me.vertices]
    isl, comps = C.islands(me)
    cls = []
    for i, p in enumerate(pts):
        if kind == "shoes":
            cls.append(("Left" if p.x > 0 else "Right") + "_leg")
            continue
        c = "core"
        for side in ("Left", "Right"):
            s0, e, wr = ph(side + "Arm"), ph(side + "ForeArm"), ph(side + "Hand")
            d1, t1 = seg(p, s0, e)
            d2, t2 = seg(p, e, wr)
            if ((d1 < 0.06 and t1 > 0.3) or (d2 < 0.06 and -0.1 < t2 < 1.08)) \
                    and sampler.distance(p, side + "_arm") < sampler.distance(p, "core"):
                c = side + "_arm"
        if c == "core" and p.z < 0.33 and max(pts[j].z for j in comps[isl[i]]) < 0.34:
            c = ("Left" if p.x > 0 else "Right") + "_cuff"
        cls.append(c)
    if kind != "shoes":
        for comp in comps:
            n_arm = sum(1 for j in comp if cls[j].endswith("_arm"))
            if n_arm < 0.5 * len(comp):
                for j in comp:
                    if cls[j].endswith("_arm"):
                        cls[j] = "core"
    W = []
    for p, c in zip(pts, cls):
        if c.endswith(("_arm", "_leg")):
            W.append(nearest(p, c))
        elif c.endswith("_cuff"):
            W.append(nearest(p, c.replace("cuff", "leg")))
        else:
            w = nearest(p, "all")
            s = C.sstep((0.555 - p.z) / 0.05)  # below the waist
            if s > 0:
                legw = LEGW * C.sstep((0.53 - p.z) / 0.22)
                wl = C.sstep((p.x + 0.045) / 0.09)
                centre = {"mixamorig:Hips": 1 - legw, "mixamorig:LeftUpLeg": legw * wl, "mixamorig:RightUpLeg": legw * (1 - wl)}
                own = nearest(p, ("Left" if p.x > 0 else "Right") + "_lower")
                m = C.sstep((abs(p.x) - 0.005) / 0.035)
                skirt = {k: (1 - m) * x for k, x in centre.items()}
                for k, x in own.items():
                    skirt[k] = skirt.get(k, 0) + m * x
                acc = {k: (1 - s) * x for k, x in w.items()}
                for k, x in skirt.items():
                    acc[k] = acc.get(k, 0) + s * x
                w = acc
            W.append(w)
    F = [C.top4(w) for w in C.MeshGraph(me).smooth(W, SMOOTH)]

    # Inverse skinning: un-pose to the T-pose (a no-op when the rig is at rest).
    skin = {pb.name: pb.matrix @ arm.data.bones[pb.name].matrix_local.inverted() for pb in P}
    custom = me.has_custom_normals
    if custom:
        cn = [Vector(n.vector) for n in me.corner_normals]
        loop_vert = [l.vertex_index for l in me.loops]
    rot = []
    for i, p in enumerate(pts):
        m = Matrix(((0, 0, 0, 0),) * 4)
        for k, x in F[i].items():
            if k in skin:
                m = m + skin[k] * x
        if abs(m.determinant()) < 1e-9:
            m = Matrix.Identity(4)
        mi = m.inverted()
        pts[i] = mi @ p
        rot.append(mi.to_3x3())
    obj.parent = arm
    obj.matrix_parent_inverse.identity()
    obj.matrix_basis = Matrix.Identity(4)
    for v, p in zip(me.vertices, pts):
        v.co = p
    if custom:
        to_arm = (ainv.to_3x3() @ mw.to_3x3()).inverted().transposed()
        me.normals_split_custom_set([(rot[loop_vert[j]].inverted().transposed() @ (to_arm @ cn[j])).normalized()
                                     for j in range(len(cn))])
    for md in [m for m in obj.modifiers if m.type == "ARMATURE"]:
        obj.modifiers.remove(md)
    C.write_weights(obj, F)
    if "hides_body_parts" not in obj:
        obj["hides_body_parts"] = ""
    print("RIG", obj.name, kind, len(me.vertices), "verts", dict(Counter(cls)))


for obj, kind in specs:
    rig(obj, kind)
for pb in P:
    pb.matrix_basis.identity()
arm.data.pose_position = "REST"
C.save_copy(out)
