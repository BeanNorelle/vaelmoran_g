@tool
extends "res://characters/import_walker.gd"

# Vaelmoran female (exported from vaelmoran_female_165.blend). Same Mixamo rig
# and drift removal as the old walker; the idle's prompt-length name is
# shortened so code can refer to it.

## What the figure wears until an inventory dresses it (and in the editor).
const DEFAULT_OUTFIT := ["traveling_tunic_02", "traveling_shoes_01"]

const RENAME := {
	"a relax idle standing animation_ still occasionally shifting we": &"idle",
}

func _post_import(scene: Node) -> Object:
	super._post_import(scene)
	preload("res://characters/vaelmoran_outfit.gd").wear(scene, DEFAULT_OUTFIT)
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
