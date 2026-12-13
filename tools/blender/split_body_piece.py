"""Cut a hideable piece out of the body mesh, so clothing can hide skin under it.

    Torso-band piece (between two heights, faces weighted to Hips/Spine*):
      blender -b IN.blend --python tools/blender/split_body_piece.py -- OUT.blend band NAME LO HI [SIDE_Z SIDE_NX]

    Arm pieces (body_upperarms, and body_forearms up to a sleeve's reach):
      blender -b IN.blend --python tools/blender/split_body_piece.py -- OUT.blend arms SLEEVE_GARMENT [MARGIN=0.02]

Faces move from "vaelmoran_female" into a new object with the same weights,
material and custom normals (carried through a temporary corner attribute, so
no shading seam appears along the cut). The piece gets body_part = NAME and
starts hidden. Pieces used so far (heights in metres, T-pose, 0.98 m model):
  body_torso  band 0.60 0.70 0.62 0.5   (keeps sides under the armholes, which
                                         show through a sleeveless armhole)
  body_waist  band 0.555 0.60
  body_upperarms / body_forearms  arms traveling_tunic_02 0.02
Then list the piece in each garment's hides_body_parts that covers it.
"""
import os
import sys

import bmesh
import bpy

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import _common as C  # noqa: E402

a = C.args()
if len(a) < 3:
    raise SystemExit(__doc__)
out, mode = a[0], a[1]
body = bpy.data.objects[C.BODY]
me = body.data
mw = body.matrix_world
corner = [tuple(n.vector) for n in me.corner_normals]
attr = me.attributes.new("orig_normal", "FLOAT_VECTOR", "CORNER")
attr.data.foreach_set("vector", [c for n in corner for c in n])
names = {g.index: g.name for g in body.vertex_groups}
dom = []
for v in me.vertices:
    ws = sorted(((g.weight, names[g.group]) for g in v.groups), reverse=True)
    dom.append(C.short(ws[0][1]) if ws else "")


def keep_only(obj, keep):
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bm.faces.ensure_lookup_table()
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if not keep(f.index)], context="FACES")
    bm.to_mesh(obj.data)
    bm.free()
    m = obj.data
    vals = [0.0] * (len(m.loops) * 3)
    m.attributes["orig_normal"].data.foreach_get("vector", vals)
    m.normals_split_custom_set([vals[i:i + 3] for i in range(0, len(vals), 3)])
    m.attributes.remove(m.attributes["orig_normal"])


def make_piece(name, faces):
    piece = body.copy()
    piece.data = me.copy()
    piece.name = piece.data.name = name
    for coll in body.users_collection:
        coll.objects.link(piece)
    keep_only(piece, lambda i: i in faces)
    piece["body_part"] = name
    piece.hide_set(True)
    piece.hide_render = True
    print("PIECE", name, "faces", len(piece.data.polygons))


if mode == "band":
    name, lo, hi = a[2], float(a[3]), float(a[4])
    side_z = float(a[5]) if len(a) > 5 else 9.0
    side_nx = float(a[6]) if len(a) > 6 else 2.0
    nm = mw.to_3x3().inverted().transposed()
    torso = ("Hips", "Spine", "Spine1", "Spine2")

    def ok(p):
        z = (mw @ p.center).z
        if not (lo <= z < hi) or not all(dom[i] in torso for i in p.vertices):
            return False
        return not (z > side_z and abs((nm @ p.normal).normalized().x) > side_nx)

    take = {p.index for p in me.polygons if ok(p)}
    make_piece(name, take)
    keep_only(body, lambda i: i not in take)
elif mode == "arms":
    sleeve = bpy.data.objects[a[2]]
    margin = float(a[3]) if len(a) > 3 else 0.02
    xs = [(sleeve.matrix_world @ v.co).x for v in sleeve.data.vertices]
    reach = {1: max(xs), -1: -min(xs)}

    def piece_of(p):
        ds = {dom[i] for i in p.vertices}
        side = 1 if (mw @ p.center).x > 0 else -1
        if all(d in ("LeftArm", "RightArm") for d in ds):
            return "body_upperarms"
        if all(d in ("LeftForeArm", "RightForeArm") for d in ds) and \
                max(abs((mw @ me.vertices[i].co).x) for i in p.vertices) < reach[side] - margin:
            return "body_forearms"
        return None

    pid = {p.index: piece_of(p) for p in me.polygons}
    for name in ("body_upperarms", "body_forearms"):
        make_piece(name, {i for i, n in pid.items() if n == name})
    keep_only(body, lambda i: pid[i] is None)
else:
    raise SystemExit("mode must be band or arms")
print("Body faces left", len(body.data.polygons))
C.save_copy(out)
