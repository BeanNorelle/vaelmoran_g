@tool
extends "res://characters/import_walker.gd"

# Vaelmoran female (exported from vaelmoran_female_166.blend). Same Mixamo rig
# and drift removal as the old walker; the idle's prompt-length name is
# shortened so code can refer to it.

## What the figure wears until an inventory dresses it (and in the editor).
const DEFAULT_OUTFIT := ["traveling_tunic_02", "traveling_shoes_01"]

const RENAME := {
	"a relax idle standing animation_ still occasionally shifting we": &"idle",
}

func _post_import(scene: Node) -> Object:
	super._post_import(scene)
	var outfit := preload("res://characters/vaelmoran_outfit.gd")
	outfit.wear(scene, DEFAULT_OUTFIT, outfit.FULL_BODY_HIDES)
	var player: AnimationPlayer = scene.get_node("AnimationPlayer")
	var library := player.get_animation_library(&"")
	for old in RENAME:
		if library.has_animation(old):
			library.rename_animation(old, RENAME[old])
	var skeleton := scene.find_child("Skeleton3D", true, false) as Skeleton3D
	if skeleton != null and library.has_animation(&"run") and library.has_animation(&"idle"):
		settle_run(library.get_animation(&"run"), library.get_animation(&"idle"), skeleton)
	return scene


const HIPS := "mixamorig_Hips"
const SPINE := ["mixamorig_Spine", "mixamorig_Spine1", "mixamorig_Spine2"]
const UPPER := ["mixamorig_Neck", "mixamorig_Head"]
## Average forward lean of the run, hips to head, in degrees. The take leans
## about 34 degrees; the walk about 1.
const RUN_LEAN := 10.0
## How much of the run's arm swing is kept (1 = as taken).
const RUN_ARM_SWING := 0.35
const ARMS := ["mixamorig_LeftArm", "mixamorig_LeftForeArm", "mixamorig_RightArm", "mixamorig_RightForeArm"]
## Extra downward head tilt in the run, in degrees, on top of the spine fix.
const RUN_HEAD_DOWN := 25.0


# The run take sits its hips well ahead of where the idle and walk keep them and
# pitches the torso far forward, so blending into it lurches. Pin the hips over
# the idle's spot (height and bob untouched) and tilt the spine back, a third at
# each spine bone, until the average lean is RUN_LEAN. Legs are left as taken.
func settle_run(run: Animation, idle: Animation, skeleton: Skeleton3D) -> void:
	var hip_pos := _track(run, HIPS, Animation.TYPE_POSITION_3D)
	var idle_pos := _track(idle, HIPS, Animation.TYPE_POSITION_3D)
	if hip_pos >= 0 and idle_pos >= 0:
		var anchor: Vector3 = idle.track_get_key_value(idle_pos, 0)
		for k in run.track_get_key_count(hip_pos):
			var p: Vector3 = run.track_get_key_value(hip_pos, k)
			run.track_set_key_value(hip_pos, k, Vector3(anchor.x, p.y, anchor.z))

	for bone in [HIPS] + SPINE + UPPER:
		if _track(run, bone, Animation.TYPE_ROTATION_3D) < 0 or skeleton.find_bone(bone) < 0:
			return
	# Lean responds almost linearly to the tilt; two secant steps land on it.
	var source := run.duplicate(true) as Animation
	var tilt := 0.0
	var lean := _lean(source, skeleton)
	var gain := 0.66
	for attempt in 3:
		var next := tilt + (RUN_LEAN - lean) / gain
		_tilt_spine(source, run, deg_to_rad(next))
		var measured := _lean(run, skeleton)
		if not is_equal_approx(next, tilt):
			gain = clampf((measured - lean) / (next - tilt), 0.2, 1.5)
		tilt = next
		lean = measured
	_calm_arms(run)
	_lower_head(run)


# Pulls each arm bone toward its average pose, so the swing shrinks around the
# same centre instead of flailing.
func _calm_arms(run: Animation) -> void:
	for bone in ARMS:
		var t := _track(run, bone, Animation.TYPE_ROTATION_3D)
		if t < 0:
			continue
		var count := run.track_get_key_count(t)
		var first: Quaternion = run.track_get_key_value(t, 0)
		var sum := Vector4.ZERO
		for k in count:
			var q: Quaternion = run.track_get_key_value(t, k)
			if q.dot(first) < 0.0:
				q = -q
			sum += Vector4(q.x, q.y, q.z, q.w)
		sum = sum.normalized()
		var mean := Quaternion(sum.x, sum.y, sum.z, sum.w)
		for k in count:
			var q: Quaternion = run.track_get_key_value(t, k)
			run.track_set_key_value(t, k, mean.slerp(q, RUN_ARM_SWING).normalized())


# Pitches the head forward about the skeleton's X axis, after everything above it.
func _lower_head(run: Animation) -> void:
	var head := _track(run, "mixamorig_Head", Animation.TYPE_ROTATION_3D)
	if head < 0:
		return
	var step := Quaternion(Vector3.RIGHT, deg_to_rad(RUN_HEAD_DOWN))
	var source := run.duplicate(true) as Animation
	for k in run.track_get_key_count(head):
		var t := run.track_get_key_time(head, k)
		var parent := Quaternion.IDENTITY
		for bone in [HIPS] + SPINE + ["mixamorig_Neck"]:
			parent = parent * source.rotation_track_interpolate(_track(source, bone, Animation.TYPE_ROTATION_3D), t)
		var local := source.rotation_track_interpolate(head, t)
		run.track_set_key_value(head, k, (parent.inverse() * step * parent * local).normalized())


# Hips-to-head direction, pitched toward +Z, averaged over the clip.
func _lean(clip: Animation, skeleton: Skeleton3D) -> float:
	var total := 0.0
	var samples := 24
	for i in samples:
		var t := clip.length * i / samples
		var at := Transform3D.IDENTITY
		for bone in SPINE + UPPER:
			var rot := clip.rotation_track_interpolate(_track(clip, bone, Animation.TYPE_ROTATION_3D), t)
			at = at * Transform3D(Basis(rot), skeleton.get_bone_rest(skeleton.find_bone(bone)).origin)
		var hips := clip.rotation_track_interpolate(_track(clip, HIPS, Animation.TYPE_ROTATION_3D), t)
		var up := hips * at.origin
		total += rad_to_deg(atan2(up.z, up.y)) / samples
	return total


# Re-keys each spine bone of `run` from `source`, tilting the chain by `angle`
# about the skeleton's X axis, a third at each bone, in skeleton space after the
# corrected parents above it.
func _tilt_spine(source: Animation, run: Animation, angle: float) -> void:
	var step := Quaternion(Vector3.RIGHT, angle / SPINE.size())
	var hip_rot := _track(source, HIPS, Animation.TYPE_ROTATION_3D)
	for index in SPINE.size():
		var s := _track(run, SPINE[index], Animation.TYPE_ROTATION_3D)
		for k in run.track_get_key_count(s):
			var t := run.track_get_key_time(s, k)
			var parent := source.rotation_track_interpolate(hip_rot, t)
			for above in index:
				parent = step * parent * source.rotation_track_interpolate(_track(source, SPINE[above], Animation.TYPE_ROTATION_3D), t)
			var local := source.rotation_track_interpolate(s, t)
			run.track_set_key_value(s, k, (parent.inverse() * step * parent * local).normalized())


func _track(clip: Animation, bone: String, kind: int) -> int:
	return clip.find_track(NodePath("Armature/Skeleton3D:" + bone), kind)
