extends Node

# Dev-only: boots the real main scene, lets it settle, writes one PNG, exits.
# Run: godot --path . --rendering-driver opengl3 res://tools/shot.tscn

var _elapsed := 0.0
var _out := ""
var _basin: Node
var _samples := 0


func _ready() -> void:
	var env := OS.get_environment("SHOT_OUT")
	_out = env if env != "" else "shot.png"
	DirAccess.make_dir_recursive_absolute(_out.get_base_dir())
	var basin: Node = load("res://terrain/basin_sculpt.tscn").instantiate()
	_basin = basin
	add_child(basin)
	var at := OS.get_environment("SHOT_WALKER")
	if at != "":
		var walker := basin.find_child("Walker", true, false) as Node3D
		var parts := at.split_floats(",")
		if walker != null and parts.size() == 3:
			walker.global_position = Vector3(parts[0], parts[1], parts[2])
			print("WALKER moved to ", walker.global_position)


func _process(delta: float) -> void:
	_elapsed += delta
	# Dev aid: the hearth no longer sits at one brightness, so a single still is
	# one phase of the breath. Setting the settle time samples a few phases and
	# averages them, which is the only fair read against a steady baseline.
	var settle := float(OS.get_environment("SHOT_SETTLE"))
	if settle <= 0.0:
		settle = 8.0
	if _elapsed < settle:
		return
	# Dev aid: one still proves the flame has a shape, not that it breathes. A
	# flicker is only noise-driven if it never returns to the same value twice.
	# Sampled across seconds instead of frames, or the trace covers a quarter of
	# one noise lobe and reports the field far steadier than the eye sees it.
	if OS.get_environment("SHOT_FLICKER") != "":
		if _elapsed < 26.0:
			if _samples < 60 and fmod(_elapsed, 0.3) < delta:
				_samples += 1
				var coal := _basin.find_child("Hearth Light", true, false) as OmniLight3D
				var halo := _basin.find_child("Ember Halo", true, false) as MeshInstance3D
				print("FLICK t=%.3f energy=%.3f flare=%.3f" % [
					_elapsed, coal.light_energy, halo.material_override.get_shader_parameter("flare")])
			return
	if OS.get_environment("SHOT_PROBE") != "":
		probe()
	if OS.get_environment("SHOT_LAMPS") != "":
		lamp_slots()
	# Recorded so a still can be read against the breath it was taken in: the
	# hearth no longer sits at one energy, and a dim frame only means the fire
	# was low when the shutter fell if the number says so.
	var coal := _basin.find_child("Hearth Light", true, false) as OmniLight3D
	if coal != null:
		var halo := _basin.find_child("Ember Halo", true, false) as MeshInstance3D
		print("CAPTURE energy=%.3f flare=%.3f" % [
			coal.light_energy, halo.material_override.get_shader_parameter("flare")])
	get_viewport().get_texture().get_image().save_png(_out)
	get_tree().quit()


# Dev aid: dump which lamps the fog is actually lifting with, so a pool that
# drops out as the walker moves can be traced to a lost slot.
func lamp_slots() -> void:
	var cam := get_viewport().get_camera_3d()
	print("LAMPS cam=", cam.global_position if cam != null else Vector3.ZERO)
	for node in get_tree().current_scene.find_children("Visibility", "MeshInstance3D", true, false):
		var mat := (node as MeshInstance3D).material_override as ShaderMaterial
		if mat == null:
			continue
		var positions: PackedVector4Array = mat.get_shader_parameter("lamp_positions")
		var hues: PackedVector4Array = mat.get_shader_parameter("lamp_hues")
		print("LAMPS player=", mat.get_shader_parameter("player_position"))
		for i in positions.size():
			var p := positions[i]
			if p.w <= 0.0:
				continue
			print("LAMPS slot %d world=(%.2f, %.2f, %.2f) reach=%.2f alpha=%.3f" % [
				i, p.x, p.y, p.z, p.w, hues[i].w])


# Dev aid: the isometric camera makes it hard to guess which world point lands
# on which pixel, so ask the live projection instead of estimating.
func probe() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		print("PROBE: no camera")
		return
	print("PROBE cam_origin=", cam.global_position, " size=", cam.size, " px=", get_viewport().get_visible_rect().size)
	var scene := get_tree().current_scene
	for light in scene.find_children("*", "OmniLight3D", true, false):
		var omni := light as OmniLight3D
		if omni == null or not omni.is_visible_in_tree():
			continue
		print("PROBE light %s screen=%s world=%s color=%s energy=%.2f range=%.2f att=%.2f shadow=%s" % [
			omni.get_path(), cam.unproject_position(omni.global_position), omni.global_position,
			omni.light_color, omni.light_energy, omni.omni_range, omni.omni_attenuation, omni.shadow_enabled])
	for node in scene.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if mesh == null or not mesh.is_visible_in_tree():
			continue
		var bounds := mesh.global_transform * mesh.get_aabb()
		print("PROBE mesh %s screen=%s centre=%s size=%s" % [
			mesh.get_path(), cam.unproject_position(bounds.get_center()), bounds.get_center(), bounds.size])
