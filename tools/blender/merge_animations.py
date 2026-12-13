"""Add the animations from another export of the same rig to a character blend.

    blender -b vaelmoran_female_NNN.blend --python tools/blender/merge_animations.py -- SOURCE.glb OUT.blend [OLD=NEW ...]

Imports SOURCE.glb, keeps only actions whose keyframes differ from every action
already in the blend (and from each other), adds each as a muted NLA track on
"Armature" (the way the blend stores its clips), then deletes the imported
objects and their unused data. Optional OLD=NEW arguments rename kept actions,
for names that clash with a different clip already in the blend (the importer
gives those a .001 suffix). OUT.blend must not exist.

The source rig must match: the script stops if any bone's rest position differs
by more than 1 mm, since its clips would then need retargeting.
"""
import hashlib
import os
import sys

import bpy

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import _common as C  # noqa: E402

a = C.args()
if len(a) < 2:
    raise SystemExit("usage: ... merge_animations.py -- SOURCE.glb OUT.blend [OLD=NEW ...]")
src, out = a[0], a[1]
rename = dict(x.split("=", 1) for x in a[2:])


def signature(act):
    h = hashlib.md5()
    curves = []
    for layer in act.layers:
        for strip in layer.strips:
            for bag in strip.channelbags:
                curves += list(bag.fcurves)
    for fc in sorted(curves, key=lambda f: (f.data_path, f.array_index)):
        h.update(f"{fc.data_path}{fc.array_index}".encode())
        for k in fc.keyframe_points:
            h.update(f"{k.co[0]:.2f},{k.co[1]:.4f};".encode())
    return h.hexdigest()


old_actions = set(bpy.data.actions)
old_objects = set(bpy.data.objects)
target = C.armature()
bpy.ops.import_scene.gltf(filepath=src)
new_objects = [o for o in bpy.data.objects if o not in old_objects]
source = next(o for o in new_objects if o.type == "ARMATURE")

worst = 0.0
for b in target.data.bones:
    sb = source.data.bones.get(b.name)
    if sb is None:
        raise SystemExit(f"Source rig has no bone {b.name}")
    worst = max(worst, ((source.matrix_world @ sb.head_local) - (target.matrix_world @ b.head_local)).length)
if worst > 0.001:
    raise SystemExit(f"Source rest pose differs by {worst * 100:.2f} cm: retarget instead")

known = {signature(x) for x in old_actions}
kept, dropped = [], 0
for act in sorted((x for x in bpy.data.actions if x not in old_actions), key=lambda x: x.name):
    s = signature(act)
    if s in known:
        bpy.data.actions.remove(act)
        dropped += 1
    else:
        known.add(s)
        kept.append(act)
for o in new_objects:
    bpy.data.objects.remove(o, do_unlink=True)

for act in kept:
    if act.name in rename:
        act.name = rename[act.name]
    if act.name.endswith(".001"):
        print("WARNING: name clash left as", repr(act.name), "- pass OLD=NEW to rename it")
    track = target.animation_data.nla_tracks.new()
    track.name = act.name
    strip = track.strips.new(act.name, 0, act)
    if act.slots:
        strip.action_slot = act.slots[0]
    track.mute = True
    print("ADDED", repr(act.name), tuple(act.frame_range))

bpy.data.orphans_purge(do_recursive=True)
print("DROPPED duplicates", dropped, "ADDED", len(kept), "TOTAL actions", len(bpy.data.actions))
C.save_copy(out)
