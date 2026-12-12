@tool
extends EditorScenePostImport

func _post_import(scene: Node) -> Object:
	var player: AnimationPlayer = scene.get_node("AnimationPlayer")
	for name in player.get_animation_list():
		var clip := player.get_animation(name)
		clip.loop_mode = Animation.LOOP_LINEAR
		for track in clip.get_track_count():
			if clip.track_get_type(track) != Animation.TYPE_POSITION_3D:
				continue
			if clip.track_get_path(track).get_concatenated_subnames() != "mixamorig_Hips":
				continue
			# Remove net horizontal travel, keeping vertical motion and hip sway.
			var count := clip.track_get_key_count(track)
			if count < 2: continue
			var first: Vector3 = clip.track_get_key_value(track, 0)
			var last: Vector3 = clip.track_get_key_value(track, count - 1)
			var drift := (last - first) * Vector3(1, 0, 1)
			var begin := clip.track_get_key_time(track, 0)
			var end := clip.track_get_key_time(track, count - 1)
			for key in count:
				var position: Vector3 = clip.track_get_key_value(track, key)
				var progress := inverse_lerp(begin, end, clip.track_get_key_time(track, key))
				clip.track_set_key_value(track, key, position - drift * progress)
	return scene
