"""Key the jump_grab_hang clip on the Vaelmoran rig and save a new blend.

    blender -b vaelmoran_female_NNN.blend --python tools/blender/make_jump_grab_hang.py -- OUT.blend

4 seconds at 24 fps, no loop. She starts from the idle's first pose, bends her
knees (0-0.5 s), jumps straight up and catches an overhead bar with both hands
shoulder-width apart (0.5-1 s), absorbs the catch with a small swing (1-1.5 s)
and settles into a dead hang that holds to the end: arms straight, shoulders
shrugged, knees a little bent, feet off the ground. No pull-up and no landing.

The bar is invisible and sits BAR_ABOVE_HIPS above her standing hips. Every
bone is keyed on every frame (location, rotation, scale), like the Tripo clips,
and the action goes on a muted NLA track of its own so the export picks it up.

Arms and legs are posed with an analytic two-bone IK; the body hangs from the
bar at whatever height keeps the arms at the wanted extension. Nothing else in
the blend changes.
"""
import math
import os
import sys

import bpy
from mathutils import Matrix, Quaternion, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import _common as C  # noqa: E402

NAME = "jump_grab_hang"
IDLE = "a relax idle standing animation. still occasionally shifting we"
FPS = 24
END = 96  # 4 s

GRIP_HALF_WIDTH = 0.095  # wrist x from the middle (rig units; the game scales x2.196)
BAR_ABOVE_HIPS = 0.62    # wrist height on the bar above the standing hips
CATCH = 24               # frame the hands close on the bar

out = C.args()[0] if C.args() else None
if not out:
    raise SystemExit("usage: blender -b FILE.blend --python make_jump_grab_hang.py -- OUT.blend")

arm = C.armature()
bones = arm.data.bones
ORDER = [b.name for b in bones]  # parents come before children
PARENT = {b.name: (b.parent.name if b.parent else None) for b in bones}
REST = {b.name: b.matrix_local.copy() for b in bones}
OFFSET = {n: (REST[PARENT[n]].inverted() @ REST[n]) if PARENT[n] else REST[n] for n in ORDER}


def B(n):
    return "mixamorig:" + n


def rx(deg):
    return Matrix.Rotation(math.radians(deg), 4, "X")


# ---------------------------------------------------------------- tracks

def smooth(keys):
    """Catmull-Rom through (frame, value) keys, flat at both ends."""
    keys = sorted(keys, key=lambda k: k[0])

    def at(f):
        if f <= keys[0][0]:
            return keys[0][1]
        if f >= keys[-1][0]:
            return keys[-1][1]
        i = max(j for j in range(len(keys)) if keys[j][0] <= f)
        (f0, p0), (f1, p1) = keys[i], keys[i + 1]
        span = f1 - f0
        t = (f - f0) / span

        def tangent(j):
            if j == 0 or j == len(keys) - 1:
                return p0 * 0
            (fa, pa), (fb, pb) = keys[j - 1], keys[j + 1]
            return (pb - pa) * (span / (fb - fa))

        m0, m1 = tangent(i), tangent(i + 1)
        t2, t3 = t * t, t * t * t
        return p0 * (2 * t3 - 3 * t2 + 1) + m0 * (t3 - 2 * t2 + t) + p1 * (-2 * t3 + 3 * t2) + m1 * (t3 - t2)
    return at


def ease(keys):
    """Smoothstep between (frame, value) keys: no overshoot."""
    keys = sorted(keys, key=lambda k: k[0])

    def at(f):
        if f <= keys[0][0]:
            return keys[0][1]
        if f >= keys[-1][0]:
            return keys[-1][1]
        i = max(j for j in range(len(keys)) if keys[j][0] <= f)
        (f0, a), (f1, b) = keys[i], keys[i + 1]
        t = (f - f0) / (f1 - f0)
        t = t * t * (3 - 2 * t)
        return a + (b - a) * t
    return at


# ---------------------------------------------------------------- idle pose

def channelbag(action):
    return action.layers[0].strips[0].channelbag(action.slots[0])


def eval_action(action, frame):
    basis = {}
    vals = {}
    for fc in channelbag(action).fcurves:
        name = fc.data_path.split('"')[1]
        prop = fc.data_path.split(".")[-1]
        vals.setdefault(name, {}).setdefault(prop, {})[fc.array_index] = fc.evaluate(frame)
    for n in ORDER:
        v = vals.get(n, {})
        loc = Vector([v.get("location", {}).get(i, 0.0) for i in range(3)])
        q = v.get("rotation_quaternion", {})
        rot = Quaternion([q.get(0, 1.0), q.get(1, 0.0), q.get(2, 0.0), q.get(3, 0.0)]).normalized()
        s = v.get("scale", {})
        scl = Vector([s.get(i, 1.0) for i in range(3)])
        basis[n] = Matrix.LocRotScale(loc, rot, scl)
    return basis


IDLE_BASIS = eval_action(bpy.data.actions[IDLE], 0)


class Pose:
    """Bone bases plus armature-space pose matrices computed from them."""

    def __init__(self, basis):
        self.basis = {n: m.copy() for n, m in basis.items()}
        self.cache = {}

    def P(self, n):
        if n not in self.cache:
            par = PARENT[n]
            m = OFFSET[n] @ self.basis[n]
            self.cache[n] = (self.P(par) @ m) if par else m
        return self.cache[n]

    def set(self, n, M):
        par = PARENT[n]
        base = (self.P(par) @ OFFSET[n]) if par else OFFSET[n]
        self.basis[n] = base.inverted() @ M
        self.cache.clear()

    def head(self, n):
        return self.P(n).translation.copy()

    def rot3(self, n):
        return self.P(n).to_3x3().normalized()

    def turn(self, n, q, pivot=None):
        """Rotate bone n (and so its children) by q about a world point."""
        M = self.P(n)
        pivot = M.translation.copy() if pivot is None else pivot
        R = Matrix.Translation(pivot) @ q.to_matrix().to_4x4() @ Matrix.Translation(-pivot)
        self.set(n, R @ M)

    def aim(self, n, point, child=None):
        """Turn bone n so `child`'s head (or n's own Y axis) points at `point`.
        The Tripo clips key small offsets on child bones, so a child's head
        is not always on its parent's axis."""
        M = self.P(n)
        cur = (self.head(child) - M.translation) if child else M.col[1].xyz
        want = (point - M.translation).normalized()
        self.turn(n, cur.normalized().rotation_difference(want))

    def orient(self, n, R3):
        self.set(n, Matrix.Translation(self.head(n)) @ R3.to_4x4())

    def two_bone(self, upper, lower, end, target, pole, reach=0.999):
        s = self.head(upper)
        l1 = (self.head(lower) - s).length
        l2 = (self.head(end) - self.head(lower)).length
        d_vec = target - s
        d = min(d_vec.length, (l1 + l2) * reach)
        u = d_vec.normalized()
        w = s + u * d
        a = (l1 * l1 - l2 * l2 + d * d) / (2 * d)
        h = math.sqrt(max(l1 * l1 - a * a, 0.0))
        n = pole - u * pole.dot(u)
        n = n.normalized() if n.length > 1e-6 else Vector((0, 0, 1))
        self.aim(upper, s + u * a + n * h, lower)
        self.aim(lower, w, end)
        return w


idle = Pose(IDLE_BASIS)
H0 = idle.head(B("Hips"))
R0 = {n: idle.rot3(n) for n in ORDER}
SIDES = {"Left": 1.0, "Right": -1.0}
W0 = {s: idle.head(B(s + "Hand")) for s in SIDES}
TOE0 = {s: idle.head(B(s + "ToeBase")) for s in SIDES}
ANKLE0 = {s: idle.head(B(s + "Foot")) for s in SIDES}


def bend_dir(pose, upper, lower, end):
    s, m, e = pose.head(upper), pose.head(lower), pose.head(end)
    u = (e - s).normalized()
    n = (m - s) - u * (m - s).dot(u)
    return n.normalized()


ELBOW0 = {s: bend_dir(idle, B(s + "Arm"), B(s + "ForeArm"), B(s + "Hand")) for s in SIDES}
KNEE0 = {s: bend_dir(idle, B(s + "UpLeg"), B(s + "Leg"), B(s + "Foot")) for s in SIDES}

BAR_Z = H0.z + BAR_ABOVE_HIPS
BAR_Y = idle.head(B("LeftArm")).y - 0.01
BAR = Vector((0.0, BAR_Y, BAR_Z))
GRIP = {s: Vector((sign * GRIP_HALF_WIDTH, BAR_Y, BAR_Z)) for s, sign in SIDES.items()}


def frame3(a, b):
    a = a.normalized()
    b = (b - a * b.dot(a)).normalized()
    return Matrix((a, b, a.cross(b))).transposed()


def grip_rotation(side):
    """Hand bone pointing up, palm facing forward (-Y): an overhand grip."""
    sign = SIDES[side]
    src = frame3(Vector((sign, 0, 0)), Vector((0, 0, -1)))
    dst = frame3(Vector((0, 0, 1)), Vector((0, -1, 0)))
    return dst @ src.transposed() @ REST[B(side + "Hand")].to_3x3().normalized()


GRIP_ROT = {s: grip_rotation(s) for s in SIDES}

# ---------------------------------------------------------------- timing
# Frames are 24 fps: 12 = 0.5 s, 24 = 1.0 s, 36 = 1.5 s.

hip_pitch = ease([(0, 0.0), (4, 2.0), (12, 16.0), (16, 2.0), (19, -4.0), (CATCH, 0.0)])
spine_pitch = ease([(0, 0.0), (12, 4.0), (16, 0.0), (19, -3.0), (CATCH, -1.0), (34, 0.0)])
head_pitch = ease([(0, 0.0), (12, -14.0), (17, -16.0), (21, -14.0), (CATCH, -8.0), (34, -3.0)])
shrug = ease([(0, 0.0), (14, 0.0), (20, 12.0), (CATCH, 18.0), (27, 27.0), (33, 20.0), (40, 21.0)])
extension = ease([(CATCH, 0.86), (26, 0.95), (29, 0.998)])
grip_weight = ease([(0, 0.0), (15, 0.0), (22, 1.0)])
fingers = ease([(0, 0.0), (17, 0.0), (21, -0.35), (23, -0.35), (CATCH + 1, 0.85), (CATCH + 3, 1.0)])
heel = ease([(0, 0.0), (12, 0.0), (15, 16.0), (17, 42.0), (19, 45.0)])
airborne = ease([(0, 0.0), (17, 0.0), (CATCH, 1.0)])
knee_tuck = ease([(17, 0.0), (21, 1.0), (CATCH + 2, 0.4), (40, 0.0)])


def swing(f):
    """Body angle about the bar, degrees: one damped swing after the catch."""
    if f <= CATCH:
        return 0.0
    t = (f - CATCH) / FPS
    return 6.5 * math.exp(-t / 1.0) * math.sin(2 * math.pi * t / 1.45)


def breath(f):
    t = f / FPS
    return 0.7 * math.sin(2 * math.pi * (t - 1.5) / 3.2) * ease([(36, 0.0), (48, 1.0)])(f)


# Wrist path up to the catch, from the idle's hands.
def wrist_path(side):
    sign = SIDES[side]
    w0 = W0[side]
    sh = idle.head(B(side + "Arm"))
    return smooth([
        (0, w0),
        (6, w0 + Vector((0, 0.03, -0.015))),
        (12, w0 + Vector((-sign * 0.01, 0.10, -0.03))),
        (15, Vector((sign * 0.14, -0.10, H0.z + 0.06))),
        (18, Vector((sign * 0.13, -0.11, sh.z + 0.12))),
        (21, Vector((sign * 0.11, -0.05, BAR_Z + 0.03))),
        (CATCH, GRIP[side]),
    ])


WRIST = {s: wrist_path(s) for s in SIDES}

# Hip track to the catch; its last key is filled in once the catch pose is known.
HIP_DZ = [(0, 0.0), (3, -0.004), (12, -0.068), (15, -0.03), (17, 0.035), (21, 0.105)]

# ---------------------------------------------------------------- posing


def pose_body(pose, f, hips_pos, theta, extra=None):
    body = rx(theta)
    hips = Matrix.Translation(hips_pos) @ body @ rx(hip_pitch(f)) @ R0[B("Hips")].to_4x4()
    pose.set(B("Hips"), hips)
    q = Quaternion(Vector((1, 0, 0)), math.radians(spine_pitch(f)))
    for n in ("Spine", "Spine1", "Spine2"):
        pose.turn(B(n), q)
    pose.turn(B("Spine1"), Quaternion(Vector((1, 0, 0)), math.radians(breath(f))))
    pose.turn(B("Head"), Quaternion(Vector((1, 0, 0)), math.radians(head_pitch(f))))
    forward = (body.to_3x3() @ Vector((0, 1, 0))).normalized()
    for side, sign in SIDES.items():
        lift = shrug(f) + (extra or {}).get(side, 0.0)
        pose.turn(B(side + "Shoulder"), Quaternion(forward, math.radians(-sign * lift)))


def arm_ratio(pose, side):
    s = pose.head(B(side + "Arm"))
    l1 = (pose.head(B(side + "ForeArm")) - s).length
    l2 = (pose.head(B(side + "Hand")) - pose.head(B(side + "ForeArm"))).length
    return (GRIP[side] - s).length / (l1 + l2)


def arm_reach(pose):
    ratios = []
    for side in SIDES:
        s = pose.head(B(side + "Arm"))
        l1 = (pose.head(B(side + "ForeArm")) - s).length
        l2 = (pose.head(B(side + "Hand")) - pose.head(B(side + "ForeArm"))).length
        ratios.append((GRIP[side] - s).length / (l1 + l2))
    return max(ratios)


def hang_hips(f, theta, back=None):
    """Hips position hanging from the bar with the arms at extension(f), and
    the shoulders under the bar (hips `back` of it, in the body's frame).
    Her left arm is a little longer than her right, so the longer arm's
    shoulder shrugs higher until both arms reach the same extension. Returns
    the hips position and that extra shrug per side."""
    back = HANG_BACK if back is None else back
    body = rx(theta).to_3x3()
    e = extension(f)

    def place(depth, extra):
        p = Pose(IDLE_BASIS)
        pose_body(p, f, BAR + body @ Vector((0, back, -depth)), theta, extra)
        return p

    lo, hi = 0.2, 0.9
    for _ in range(30):  # the shorter arm sets the depth
        mid = (lo + hi) / 2
        p = place(mid, None)
        if min(arm_ratio(p, s) for s in SIDES) < e:
            lo = mid
        else:
            hi = mid
    depth = (lo + hi) / 2
    p = place(depth, None)
    extra = {}
    for side in SIDES:
        if arm_ratio(p, side) > e + 1e-4:
            a, b = 0.0, 25.0
            for _ in range(25):
                mid = (a + b) / 2
                if arm_ratio(place(depth, {side: mid}), side) > e:
                    a = mid
                else:
                    b = mid
            extra[side] = (a + b) / 2
    return BAR + body @ Vector((0, back, -depth)), extra


def shoulders_y(f, back):
    p = Pose(IDLE_BASIS)
    pos, extra = hang_hips(f, 0.0, back)
    pose_body(p, f, pos, 0.0, extra)
    return sum(p.head(B(s + "Arm")).y for s in SIDES) / 2


HANG_BACK = 0.0
for _ in range(3):
    HANG_BACK += BAR_Y - shoulders_y(40, HANG_BACK)


catch_hips, CATCH_EXTRA = hang_hips(CATCH, 0.0)
HIP_DZ.append((CATCH, catch_hips.z - H0.z))
hip_dz = smooth(HIP_DZ)
hip_dy = ease([(0, 0.0), (12, 0.012), (17, 0.0), (CATCH, catch_hips.y - H0.y)])


def pose_frame(f):
    pose = Pose(IDLE_BASIS)
    theta = swing(f)
    if f < CATCH:
        hips_pos = H0 + Vector((0, hip_dy(f), hip_dz(f)))
        ramp = ease([(14, 0.0), (CATCH, 1.0)])(f)
        extra = {s: v * ramp for s, v in CATCH_EXTRA.items()}
    else:
        hips_pos, extra = hang_hips(f, theta)
    pose_body(pose, f, hips_pos, theta, extra)
    body = rx(theta).to_3x3()

    # Arms and hands.
    wg = grip_weight(f)
    for side, sign in SIDES.items():
        target = GRIP[side] if f >= CATCH else WRIST[side](f)
        reach_pole = Vector((sign * 0.55, 0.55, -0.6)).normalized()
        hang_pole = body @ Vector((sign * 0.85, 0.45, 0.0)).normalized()
        pole = ELBOW0[side].lerp(reach_pole, ease([(0, 0.0), (10, 1.0)])(f)).lerp(hang_pole, wg)
        pose.two_bone(B(side + "Arm"), B(side + "ForeArm"), B(side + "Hand"), target, pole)
        hand = B(side + "Hand")
        natural = pose.rot3(hand).to_quaternion()
        grip = (body @ GRIP_ROT[side]).to_quaternion()
        pose.orient(hand, natural.slerp(grip, wg).to_matrix())
        # Fingers curl toward the palm; negative opens them.
        g = fingers(f)
        palm = (pose.rot3(hand) @ REST[hand].to_3x3().normalized().inverted() @ Vector((0, 0, -1))).normalized()
        for finger, curl in (("Index", (72, 82, 50)), ("Middle", (74, 84, 52)),
                             ("Ring", (72, 82, 50)), ("Pinky", (68, 78, 48)), ("Thumb", (20, 28, 26))):
            for j, deg in enumerate(curl, 1):
                n = B(f"{side}Hand{finger}{j}")
                y = pose.P(n).col[1].xyz.normalized()
                axis = y.cross(palm)
                if axis.length < 1e-6:
                    continue
                pose.turn(n, Quaternion(axis.normalized(), math.radians(deg * g)))

    # Legs and feet.
    air = airborne(f)
    leg_theta = swing(f - 3) * 1.15
    leg_body = rx(leg_theta).to_3x3()
    for side, sign in SIDES.items():
        hip_joint = pose.head(B(side + "UpLeg"))
        lift = rx(heel(f)).to_3x3()
        ground_ankle = TOE0[side] + lift @ (ANKLE0[side] - TOE0[side])
        tuck = knee_tuck(f)
        hang_offset = Vector((sign * 0.004, 0.06 + 0.05 * tuck, -0.453 + 0.04 * tuck))
        air_ankle = hip_joint + leg_body @ hang_offset
        target = ground_ankle.lerp(air_ankle, air)
        pole = KNEE0[side].lerp(leg_body @ Vector((sign * 0.12, -1.0, 0.0)).normalized(), ease([(0, 0.0), (8, 1.0)])(f))
        pose.two_bone(B(side + "UpLeg"), B(side + "Leg"), B(side + "Foot"), target, pole)
        foot = B(side + "Foot")
        ground_rot = (lift @ R0[foot]).to_quaternion()
        air_rot = (leg_body @ rx(38).to_3x3() @ R0[foot]).to_quaternion()
        pose.orient(foot, ground_rot.slerp(air_rot, air).to_matrix())
        toe = B(side + "ToeBase")
        natural = pose.rot3(toe).to_quaternion()
        pose.orient(toe, R0[toe].to_quaternion().slerp(natural, max(air, 0.0)).to_matrix())
    return pose


# ---------------------------------------------------------------- keying

action = bpy.data.actions.new(NAME)
slot = action.slots.new("OBJECT", "Armature")
layer = action.layers.new("Layer")
strip = layer.strips.new(type="KEYFRAME")
bag = strip.channelbag(slot, ensure=True)

curves = {}
for n in ORDER:
    for prop, size in (("location", 3), ("rotation_quaternion", 4), ("scale", 3)):
        for i in range(size):
            fc = bag.fcurves.new(f'pose.bones["{n}"].{prop}', index=i, group_name=n)
            fc.keyframe_points.add(END + 1)
            curves[(n, prop, i)] = fc

last_q = {}
lowest_toe = []
for f in range(END + 1):
    pose = pose_frame(f)
    for n in ORDER:
        loc, q, scl = pose.basis[n].decompose()
        if n in last_q and q.dot(last_q[n]) < 0:
            q = -q
        last_q[n] = q
        for prop, vals in (("location", loc), ("rotation_quaternion", q), ("scale", scl)):
            for i, v in enumerate(vals):
                kp = curves[(n, prop, i)].keyframe_points[f]
                kp.co = (f, v)
                kp.interpolation = "LINEAR"
    lowest_toe.append(min(pose.P(B(s + "Toe_End")).translation.z for s in SIDES))
    if f in (0, 12, 17, CATCH, 30, 36, 60, END):
        print(f"frame {f:3d}: hips z {pose.head(B('Hips')).z:.3f}  swing {swing(f):+.1f}  "
              f"lowest toe {lowest_toe[-1]:.3f}  arms L {arm_ratio(pose, 'Left'):.3f} R {arm_ratio(pose, 'Right'):.3f}")
for fc in curves.values():
    fc.update()

print(f"standing hips {H0.z:.3f}, bar (wrists) {BAR_Z:.3f}, toes from {CATCH + 6}: lowest {min(lowest_toe[CATCH + 6:]):.3f}")

ad = arm.animation_data
template = ad.nla_tracks[0]
track = ad.nla_tracks.new()
track.name = NAME
nla = track.strips.new(NAME, 1, action)
nla.action_slot = slot
nla.blend_type = template.strips[0].blend_type
nla.extrapolation = template.strips[0].extrapolation
track.mute = template.mute
arm.data.pose_position = "REST"  # the blends are saved in Rest Position
bpy.ops.wm.save_as_mainfile(filepath=out, copy=False)
print("SAVED", out, "with", len(bpy.data.actions), "actions")
