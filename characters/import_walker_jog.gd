@tool
extends "res://characters/import_walker.gd"

func _post_import(scene: Node) -> Object:
	super._post_import(scene)
	var player: AnimationPlayer = scene.get_node("AnimationPlayer")
	var library := player.get_animation_library(&"")
	# Sample the original take. The editor can supply an already processed
	# animation library during reimport, whose jog is shorter than this window.
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	if document.append_from_file(get_source_file(), state) != OK:
		push_error("Could not read the original jog animation")
		return scene
	var original := document.generate_scene(state)
	var original_player := original.find_child("AnimationPlayer", true, false) as AnimationPlayer
	var stride := bake_jog_stride(original_player.get_animation(&"jogging_001"), player.get_animation(&"standing idle animation_001"))
	original.free()
	library.remove_animation(&"jogging_001")
	library.add_animation(&"jogging_001", stride)
	return scene

func bake_jog_stride(source: Animation, idle: Animation) -> Animation:
	# Frames 61 and 83 of the 30 Hz take match the same phase of a steady stride.
	var stride := Animation.new()
	stride.length = 22.0 / 30.0
	stride.loop_mode = Animation.LOOP_LINEAR
	for index in source.get_track_count():
		var kind := source.track_get_type(index)
		var path := source.track_get_path(index)
		var track := stride.add_track(kind)
		stride.track_set_path(track, path)
		var hip := kind == Animation.TYPE_POSITION_3D and path.get_concatenated_subnames() == "mixamorig_Hips"
		var anchor := Vector3.ZERO
		if hip:
			anchor = idle.position_track_interpolate(idle.find_track(path, kind), 0.0)
		for frame in range(23):
			var time := (61 + frame) / 30.0
			var seam := smoothstep(19.0, 22.0, frame)
			var phase := (61 + frame - 22) / 30.0
			match kind:
				Animation.TYPE_POSITION_3D:
					var p := source.position_track_interpolate(index, time).lerp(source.position_track_interpolate(index, phase), seam)
					if hip:
						p.x = anchor.x
						p.z = anchor.z
					stride.position_track_insert_key(track, frame / 30.0, p)
				Animation.TYPE_ROTATION_3D:
					var q := source.rotation_track_interpolate(index, time).slerp(source.rotation_track_interpolate(index, phase), seam)
					stride.rotation_track_insert_key(track, frame / 30.0, q)
				Animation.TYPE_SCALE_3D:
					var s := source.scale_track_interpolate(index, time).lerp(source.scale_track_interpolate(index, phase), seam)
					stride.scale_track_insert_key(track, frame / 30.0, s)
	return stride
