@tool
extends "res://characters/import_walker.gd"

# Vaelmoran female (exported from vaelmoran_female_170.blend). Same Mixamo rig
# and drift removal as the old walker; the idle's prompt-length name is
# shortened so code can refer to it.

## What the figure wears until an inventory dresses it (and in the editor).
const DEFAULT_OUTFIT := ["traveling_tunic_02", "traveling_shoes_01"]

const RENAME := {
	"a relax idle standing animation_ still occasionally shifting we": &"idle",
	"Run forward at a slow_ relaxed pace with short_ controlled stri": &"relaxed_run",
}

## Clips that play once and hold their last pose instead of looping.
const ONE_SHOT := [&"jump_grab_hang"]

func _post_import(scene: Node) -> Object:
	super._post_import(scene)
	var outfit := preload("res://characters/vaelmoran_outfit.gd")
	outfit.wear(scene, DEFAULT_OUTFIT, outfit.FULL_BODY_HIDES)
	var player: AnimationPlayer = scene.get_node("AnimationPlayer")
	var library := player.get_animation_library(&"")
	for old in RENAME:
		if library.has_animation(old):
			library.rename_animation(old, RENAME[old])
	for clip in ONE_SHOT:
		if library.has_animation(clip):
			library.get_animation(clip).loop_mode = Animation.LOOP_NONE
	var skeleton := scene.find_child("Skeleton3D", true, false) as Skeleton3D
	if skeleton != null and library.has_animation(&"run") and library.has_animation(&"idle"):
		settle_run(library.get_animation(&"run"), library.get_animation(&"idle"), skeleton)
	if library.has_animation(&"relaxed_run") and library.has_animation(&"idle"):
		var looped := loop_steady(library.get_animation(&"relaxed_run"), library.get_animation(&"idle"), RELAXED_RUN_STEADY)
		library.remove_animation(&"relaxed_run")
		library.add_animation(&"relaxed_run", looped)
	return scene


## Part of the relaxed run take that is a steady run, in seconds; after this
## she slows to a stop.
const RELAXED_RUN_STEADY := Vector2(0.3, 3.5)
const LOOP_FPS := 30.0
const SEAM_FRAMES := 6


# Cuts a seamless loop out of the steady stretch of a take: the start and end
# times whose whole-body poses match best (1.3 to 2.6 s apart, a few strides),
# with the last frames eased into the first. The hips keep their bob and sway
# but are centred over the idle's spot.
func loop_steady(source: Animation, idle: Animation, steady: Vector2) -> Animation:
	var rotations: Array[int] = []
	for track in source.get_track_count():
		if source.track_get_type(track) == Animation.TYPE_ROTATION_3D:
			rotations.append(track)
	var step := 1.0 / LOOP_FPS
	var best := INF
	var start := steady.x
	var finish := steady.y
	var t0 := steady.x
	while t0 <= steady.x + 1.0:
		var t1 := t0 + 1.3
		while t1 <= minf(t0 + 2.6, steady.y):
			var cost := 0.0
			for track in rotations:
				cost += 1.0 - absf(source.rotation_track_interpolate(track, t0).dot(source.rotation_track_interpolate(track, t1)))
			if cost < best:
				best = cost
				start = t0
				finish = t1
			t1 += step
		t0 += step
	var span := finish - start
	var frames := roundi(span * LOOP_FPS)
	var loop := Animation.new()
	loop.length = frames / LOOP_FPS
	loop.loop_mode = Animation.LOOP_LINEAR
	var hip_path := NodePath("Armature/Skeleton3D:" + HIPS)
	var centre := Vector3.ZERO
	var hip_track := source.find_track(hip_path, Animation.TYPE_POSITION_3D)
	if hip_track >= 0:
		for f in frames:
			centre += source.position_track_interpolate(hip_track, start + f * step) / frames
	var idle_track := idle.find_track(hip_path, Animation.TYPE_POSITION_3D)
	var anchor: Vector3 = idle.track_get_key_value(idle_track, 0) if idle_track >= 0 else centre
	var shift := Vector3(anchor.x - centre.x, 0.0, anchor.z - centre.z)
	for track in source.get_track_count():
		var kind := source.track_get_type(track)
		if kind not in [Animation.TYPE_POSITION_3D, Animation.TYPE_ROTATION_3D, Animation.TYPE_SCALE_3D]:
			continue
		var out := loop.add_track(kind)
		loop.track_set_path(out, source.track_get_path(track))
		for f in frames + 1:
			var t := start + f * step
			var wrap := t - span
			var seam := smoothstep(frames - SEAM_FRAMES, frames, f)
			match kind:
				Animation.TYPE_POSITION_3D:
					var p := source.position_track_interpolate(track, t).lerp(source.position_track_interpolate(track, wrap), seam)
					if track == hip_track:
						p += shift
					loop.position_track_insert_key(out, f * step, p)
				Animation.TYPE_ROTATION_3D:
					loop.rotation_track_insert_key(out, f * step, source.rotation_track_interpolate(track, t).slerp(source.rotation_track_interpolate(track, wrap), seam))
				Animation.TYPE_SCALE_3D:
					loop.scale_track_insert_key(out, f * step, source.scale_track_interpolate(track, t).lerp(source.scale_track_interpolate(track, wrap), seam))
	print("relaxed_run loop: %.2f s to %.2f s (%d frames), seam cost %.3f" % [start, finish, frames, best])
	return loop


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
