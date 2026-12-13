"""Shared helpers for the Vaelmora character scripts in tools/blender.

Not run directly. Each script puts this folder on sys.path and imports it:

    import os, sys
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import _common as C

Conventions every script relies on:
  * the rig is the Mixamo skeleton on an object named "Armature";
  * the base body mesh is "vaelmoran_female", and the hideable body pieces split
    from it are named body_* and carry the custom property body_part;
  * garments carry the custom property hides_body_parts (comma list);
  * the source blends are saved with the armature in Rest Position, and every
    weight is computed in the rest (T) pose, in armature space.
"""
import sys
import bmesh
import bpy
from mathutils.bvhtree import BVHTree

BODY = "vaelmoran_female"


def args(defaults=()):
    """Script arguments after "--", padded with `defaults`."""
    a = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    return a + list(defaults[len(a):])


def armature():
    return bpy.data.objects["Armature"]


def short(bone):
    return bone.replace("mixamorig:", "")


def limb(bone):
    """'Left_arm', 'Right_arm', 'Left_leg', 'Right_leg' or 'core' for a bone name."""
    b = short(bone)
    for side in ("Left", "Right"):
        if b.startswith(side):
            rest = b[len(side):]
            if rest.startswith(("Arm", "ForeArm", "Hand")):
                return side + "_arm"
            if rest.startswith(("UpLeg", "Leg", "Foot", "Toe")):
                return side + "_leg"
    return "core"


def body_parts(names=None):
    """The body mesh plus its split-off pieces (all body_* objects)."""
    if names:
        return [bpy.data.objects[n] for n in names if n in bpy.data.objects]
    return [o for o in bpy.data.objects if o.type == "MESH" and (o.name == BODY or o.name.startswith("body_"))]


class BodySampler:
    """Nearest-surface skin weights from the body, optionally limited to limbs.

    Built from the evaluated body meshes in the armature's current pose (normally
    the rest pose) in armature space. `nearest(p, key)` returns the barycentric
    blend of the three vertex weight sets of the closest triangle in tree `key`.
    """

    def __init__(self, parts=None, skip_triangle=None):
        arm = armature()
        self.ainv = arm.matrix_world.inverted()
        dg = bpy.context.evaluated_depsgraph_get()
        self.co, self.vw, self.dom, self.tris = [], [], [], []
        for o in parts or body_parts():
            base = len(self.co)
            ev = o.evaluated_get(dg).to_mesh()
            ev.calc_loop_triangles()
            names = {g.index: g.name for g in o.vertex_groups}
            self.co += [self.ainv @ (o.matrix_world @ v.co) for v in ev.vertices]
            for v in o.data.vertices:
                w = {names[g.group]: g.weight for g in v.groups if g.weight > 0}
                self.vw.append(w)
                self.dom.append(max(w, key=w.get) if w else "")
            for t in ev.loop_triangles:
                tri = tuple(base + i for i in t.vertices)
                if skip_triangle is None or not skip_triangle(self, tri):
                    self.tris.append(tri)
            o.evaluated_get(dg).to_mesh_clear()
        self.tri_limb = [limb(self.dom[t[0]]) for t in self.tris]
        self.trees = {}
        self.add_tree("all", lambda l: True)

    def add_tree(self, key, keep):
        idx = [i for i, l in enumerate(self.tri_limb) if keep(l)]
        self.trees[key] = (BVHTree.FromPolygons(self.co, [self.tris[i] for i in idx]), idx)

    def distance(self, p, key="all"):
        return self.trees[key][0].find_nearest(p)[3]

    def nearest(self, p, key="all", keep_bone=None):
        tree, idx = self.trees[key]
        hit, _nrm, ti, dist = tree.find_nearest(p)
        a, b, c = self.tris[idx[ti]]
        pa, pb, pc = self.co[a], self.co[b], self.co[c]
        area = (pb - pa).cross(pc - pa).length or 1e-12
        wa = (pb - hit).cross(pc - hit).length / area
        wb = (pc - hit).cross(pa - hit).length / area
        wc = max(0.0, 1 - wa - wb)
        acc = {}
        for f, i in ((wa, a), (wb, b), (wc, c)):
            for k, x in self.vw[i].items():
                if keep_bone is None or keep_bone(k):
                    acc[k] = acc.get(k, 0) + f * x
        s = sum(acc.values()) or 1.0
        return {k: x / s for k, x in acc.items()}, dist


def sstep(x):
    x = max(0.0, min(1.0, x))
    return x * x * (3 - 2 * x)


class MeshGraph:
    """Edge neighbours of a mesh, with duplicate (seam) vertices welded together
    so weights never split along UV seams."""

    def __init__(self, me):
        self.nb = [[] for _ in me.vertices]
        for e in me.edges:
            x, y = e.vertices
            self.nb[x].append(y)
            self.nb[y].append(x)
        spot = {}
        for v in me.vertices:
            spot.setdefault(tuple(round(c, 5) for c in v.co), []).append(v.index)
        self.twins = [g for g in spot.values() if len(g) > 1]
        for g in self.twins:
            joined = set(j for i in g for j in self.nb[i])
            for i in g:
                self.nb[i] = list(joined - {i})

    def weld(self, W, only=None):
        for g in self.twins:
            if only is not None and not any(i in only for i in g):
                continue
            acc = {}
            for i in g:
                for k, x in W[i].items():
                    acc[k] = acc.get(k, 0) + x / len(g)
            for i in g:
                W[i] = dict(acc)
        return W

    def smooth(self, W, passes, only=None):
        """Laplacian smoothing of weight dicts (half self, half neighbours)."""
        W = self.weld(list(W), only)
        for _ in range(passes):
            new = {}
            for i in (only if only is not None else range(len(W))):
                if not self.nb[i]:
                    continue
                acc = {k: 0.5 * x for k, x in W[i].items()}
                f = 0.5 / len(self.nb[i])
                for j in self.nb[i]:
                    for k, x in W[j].items():
                        acc[k] = acc.get(k, 0) + f * x
                new[i] = acc
            for i, w in new.items():
                W[i] = w
            W = self.weld(W, only)
        return W


def top4(w):
    top = sorted(w.items(), key=lambda kv: -kv[1])[:4]
    s = sum(x for _, x in top) or 1.0
    return {k: x / s for k, x in top if x / s > 1e-3}


def islands(me):
    """Connected components: (island index per vertex, list of vertex lists)."""
    bm = bmesh.new()
    bm.from_mesh(me)
    bm.verts.ensure_lookup_table()
    seen, isl, comps = set(), [0] * len(bm.verts), []
    for v in bm.verts:
        if v.index in seen:
            continue
        stack, comp = [v], []
        seen.add(v.index)
        while stack:
            x = stack.pop()
            comp.append(x.index)
            isl[x.index] = len(comps)
            for e in x.link_edges:
                y = e.other_vert(x)
                if y.index not in seen:
                    seen.add(y.index)
                    stack.append(y)
        comps.append(comp)
    bm.free()
    return isl, comps


def write_weights(obj, weights, replace_all=True):
    """Writes per-vertex weight dicts as vertex groups and makes sure the object
    has an Armature modifier on the rig."""
    if replace_all:
        obj.vertex_groups.clear()
    groups = {g.name: g for g in obj.vertex_groups}
    for i, w in (enumerate(weights) if isinstance(weights, list) else weights.items()):
        if not replace_all:
            for g in obj.vertex_groups:
                g.remove([i])
        for k, x in w.items():
            if k not in groups:
                groups[k] = obj.vertex_groups.new(name=k)
            groups[k].add([i], x, "REPLACE")
    if not any(m.type == "ARMATURE" for m in obj.modifiers):
        obj.modifiers.new("Armature", "ARMATURE").object = armature()


def bake_into_armature_space(obj):
    """Moves a mesh's object transform into its vertices and parents it to the
    armature with an identity transform, keeping custom normals."""
    arm = armature()
    me = obj.data
    mw = obj.matrix_world.copy()
    ainv = arm.matrix_world.inverted()
    custom = me.has_custom_normals
    if custom:
        cn = [n.vector.copy() for n in me.corner_normals]
    pts = [ainv @ (mw @ v.co) for v in me.vertices]
    obj.parent = arm
    obj.matrix_parent_inverse.identity()
    obj.matrix_basis.identity()
    for v, p in zip(me.vertices, pts):
        v.co = p
    if custom:
        n3 = (ainv.to_3x3() @ mw.to_3x3()).inverted().transposed()
        me.normals_split_custom_set([(n3 @ x).normalized() for x in cn])
    return pts


def rest_pose():
    arm = armature()
    arm.data.pose_position = "REST"
    bpy.context.view_layer.update()
    return arm


def save_copy(path):
    """Saves to a new file; refuses to overwrite one (versioned files only)."""
    import os
    if os.path.exists(path):
        raise SystemExit(f"Refusing to overwrite {path}: save edits as the next version number.")
    bpy.ops.wm.save_as_mainfile(filepath=path, copy=True)
    print("SAVED", path)


def select_action(arm, prefix):
    """Plays one action directly on the armature (NLA muted), for checks."""
    for t in arm.animation_data.nla_tracks:
        t.mute = True
    if prefix is None:
        arm.animation_data.action = None
        for pb in arm.pose.bones:
            pb.matrix_basis.identity()
        return None
    act = next((a for a in bpy.data.actions if a.name.startswith(prefix)), None)
    if act is None:
        return None
    arm.animation_data.action = act
    if act.slots:
        arm.animation_data.action_slot = act.slots[0]
    return act
