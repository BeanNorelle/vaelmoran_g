extends Node3D

# Animation sandbox: one character on a gridded floor under studio or normal
# (outdoor daylight) lighting, with a panel to pick a clip, play, pause, scrub,
# step frames and change speed and blend. Everything is built here in code so
# the scene file stays a single node.
#
# Open sandbox/animation_sandbox.tscn and press F6 (Run Current Scene).
#
# Camera: right or left drag orbits, middle drag (or shift + drag) pans, wheel
#   zooms, F frames the character.
# Keys: Space play/pause, Left/Right step a frame, Up/Down previous/next clip,
#   L switch lighting, T turntable, G grid, O orthographic, R restart clip.

enum Lighting { STUDIO, NORMAL }

const CHARACTER_DIR := "res://characters/"
const DEFAULT_CHARACTER := "res://characters/vaelmoran_female_168.glb"
## Same scale the walker gives the figure in the basin, so sizes read as in game.
const CHARACTER_SCALE := 2.196
const STEP_FPS := 30.0
const FLOOR_SHADER := preload("res://sandbox/sandbox_floor.gdshader")

@export var lighting := Lighting.STUDIO
@export_range(0.0, 1.0, 0.01) var blend_time := 0.2

var character: Node3D
var player: AnimationPlayer
var clips: Array[StringName] = []
var looping := true
var turntable := false
var turntable_speed := 30.0
var yaw_degrees := 0.0

# Camera orbit.
var camera := Camera3D.new()
var pivot := Vector3(0, 1, 0)
var orbit_yaw := deg_to_rad(20.0)
var orbit_pitch := deg_to_rad(-8.0)
var distance := 4.5
var _dragging := 0

# Lighting rigs.
var world_env := WorldEnvironment.new()
var studio_env := Environment.new()
var normal_env := Environment.new()
var studio_rig := Node3D.new()
var normal_rig := Node3D.new()
var floor_material := ShaderMaterial.new()

# UI.
var ui := CanvasLayer.new()
var character_pick := OptionButton.new()
var clip_list := ItemList.new()
var play_button := Button.new()
var loop_check := CheckBox.new()
var speed_slider := HSlider.new()
var speed_label := Label.new()
var blend_slider := HSlider.new()
var blend_label := Label.new()
var timeline := HSlider.new()
var time_label := Label.new()
var lighting_pick := OptionButton.new()
var turntable_check := CheckBox.new()
var yaw_slider := HSlider.new()
var grid_check := CheckBox.new()
var ortho_check := CheckBox.new()
var info_label := Label.new()


func _ready() -> void:
	_build_world()
	_build_lighting()
	_build_ui()
	_fill_character_list()
	_apply_lighting(lighting)
	_update_camera()


# --- World -------------------------------------------------------------------

func _build_world() -> void:
	floor_material.shader = FLOOR_SHADER

	var cyc := MeshInstance3D.new()
	cyc.name = "Studio Backdrop"
	cyc.mesh = _cyclorama(18.0, 9.0, 5.0, 3.0, 9.0)
	cyc.material_override = floor_material
	studio_rig.add_child(cyc)

	var ground := MeshInstance3D.new()
	ground.name = "Ground"
	var plane := PlaneMesh.new()
	plane.size = Vector2(400, 400)
	ground.mesh = plane
	ground.material_override = floor_material
	normal_rig.add_child(ground)

	camera.name = "Sandbox Camera"
	camera.fov = 35.0
	camera.near = 0.05
	camera.far = 600.0
	add_child(camera)
	camera.make_current()

	world_env.name = "Sandbox Environment"
	add_child(world_env)
	studio_rig.name = "Studio Lighting"
	normal_rig.name = "Normal Lighting"
	add_child(studio_rig)
	add_child(normal_rig)


# A photo-studio sweep: floor running from `front` to `back`, curving up through
# a quarter circle of `radius` into a wall `height` tall, `width` across.
func _cyclorama(width: float, front: float, back: float, radius: float, height: float) -> ArrayMesh:
	var profile: Array[Vector2] = [] # (z, y)
	var normals: Array[Vector2] = []
	profile.append(Vector2(front, 0))
	normals.append(Vector2(0, 1))
	var arc_steps := 16
	for i in arc_steps + 1:
		var a := PI * 0.5 * i / arc_steps
		profile.append(Vector2(-back - radius * sin(a), radius - radius * cos(a)))
		normals.append(Vector2(sin(a), cos(a)))
	profile.append(Vector2(-back - radius, height))
	normals.append(Vector2(1, 0))

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var columns := 2
	for c in columns + 1:
		var x := -width * 0.5 + width * c / columns
		for i in profile.size():
			st.set_normal(Vector3(0, normals[i].y, normals[i].x))
			st.set_uv(Vector2(float(c) / columns, float(i) / (profile.size() - 1)))
			st.add_vertex(Vector3(x, profile[i].y, profile[i].x))
	var rows := profile.size()
	for c in columns:
		for i in rows - 1:
			var a := c * rows + i
			var b := (c + 1) * rows + i
			st.add_index(a)
			st.add_index(a + 1)
			st.add_index(b)
			st.add_index(b)
			st.add_index(a + 1)
			st.add_index(b + 1)
	return st.commit()


# --- Lighting ----------------------------------------------------------------

func _build_lighting() -> void:
	# Studio: neutral backdrop, three-point light (warm key with shadows, cool
	# fill, bright rim from behind) so silhouettes and limb overlaps read.
	studio_env.background_mode = Environment.BG_COLOR
	studio_env.background_color = Color(0.16, 0.16, 0.18)
	studio_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	studio_env.ambient_light_color = Color(0.55, 0.57, 0.62)
	studio_env.ambient_light_energy = 0.35
	studio_env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	studio_env.tonemap_exposure = 1.0

	studio_rig.add_child(_directional("Key", Vector3(-38, -40, 0), Color(1.0, 0.95, 0.88), 1.1, true))
	studio_rig.add_child(_directional("Fill", Vector3(-12, 55, 0), Color(0.78, 0.86, 1.0), 0.45, false))
	studio_rig.add_child(_directional("Rim", Vector3(-30, 165, 0), Color(1.0, 1.0, 1.0), 0.8, false))

	# Normal: open daylight, procedural sky, sun with shadows, sky ambient.
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.32, 0.5, 0.78)
	sky_material.sky_horizon_color = Color(0.68, 0.74, 0.82)
	sky_material.ground_horizon_color = Color(0.6, 0.6, 0.6)
	sky_material.ground_bottom_color = Color(0.3, 0.3, 0.3)
	var sky := Sky.new()
	sky.sky_material = sky_material
	normal_env.background_mode = Environment.BG_SKY
	normal_env.sky = sky
	normal_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	normal_env.ambient_light_energy = 0.55
	normal_env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	normal_env.tonemap_mode = Environment.TONE_MAPPER_FILMIC

	normal_rig.add_child(_directional("Sun", Vector3(-50, -35, 0), Color(1.0, 0.96, 0.9), 1.3, true))


func _directional(label: String, degrees: Vector3, color: Color, energy: float, shadows: bool) -> DirectionalLight3D:
	var light := DirectionalLight3D.new()
	light.name = label
	light.rotation_degrees = degrees
	light.light_color = color
	light.light_energy = energy
	light.shadow_enabled = shadows
	light.directional_shadow_max_distance = 25.0
	light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	return light


func _apply_lighting(which: int) -> void:
	lighting = which as Lighting
	var studio := lighting == Lighting.STUDIO
	studio_rig.visible = studio
	normal_rig.visible = not studio
	world_env.environment = studio_env if studio else normal_env
	if studio:
		floor_material.set_shader_parameter("base_color", Color(0.42, 0.42, 0.44))
		floor_material.set_shader_parameter("line_color", Color(0.31, 0.31, 0.33))
		floor_material.set_shader_parameter("fade_distance", 14.0)
	else:
		floor_material.set_shader_parameter("base_color", Color(0.3, 0.29, 0.27))
		floor_material.set_shader_parameter("line_color", Color(0.2, 0.19, 0.18))
		floor_material.set_shader_parameter("fade_distance", 40.0)
	lighting_pick.select(lighting)


# --- Character ---------------------------------------------------------------

func _fill_character_list() -> void:
	var paths: Array[String] = []
	for file in DirAccess.get_files_at(CHARACTER_DIR):
		if file.get_extension().to_lower() in ["glb", "gltf", "blend", "fbx"]:
			paths.append(CHARACTER_DIR + file)
	paths.sort()
	character_pick.clear()
	var chosen := 0
	for i in paths.size():
		character_pick.add_item(paths[i].get_file())
		character_pick.set_item_metadata(i, paths[i])
		if paths[i] == DEFAULT_CHARACTER:
			chosen = i
	if paths.is_empty():
		info_label.text = "No characters found in " + CHARACTER_DIR
		return
	character_pick.select(chosen)
	_load_character(paths[chosen])


func _load_character(path: String) -> void:
	if character != null:
		character.queue_free()
		character = null
		player = null
	var packed := load(path) as PackedScene
	if packed == null:
		info_label.text = "Could not load " + path
		return
	character = packed.instantiate() as Node3D
	character.name = "Character"
	character.scale = Vector3.ONE * CHARACTER_SCALE
	add_child(character)
	_apply_yaw()

	var players := character.find_children("*", "AnimationPlayer", true, false)
	player = players[0] as AnimationPlayer if not players.is_empty() else null
	clips.clear()
	clip_list.clear()
	if player == null:
		info_label.text = "%s has no AnimationPlayer" % path.get_file()
	else:
		for clip in player.get_animation_list():
			if clip == &"RESET":
				continue
			clips.append(StringName(clip))
			var anim := player.get_animation(clip)
			clip_list.add_item("%s   (%.2fs)" % [clip, anim.length])
		info_label.text = "%d clips" % clips.size()
		if not clips.is_empty():
			var start := clips.find(&"idle")
			_play_clip(maxi(start, 0), false)
	_frame_character()


func _play_clip(index: int, blend := true) -> void:
	if player == null or index < 0 or index >= clips.size():
		return
	clip_list.select(index)
	clip_list.ensure_current_is_visible()
	var clip := clips[index]
	_apply_loop(player.get_animation(clip))
	player.play(clip, blend_time if blend else 0.0)
	player.seek(0.0, true)
	timeline.max_value = player.get_animation(clip).length
	_update_play_button()


func _apply_loop(anim: Animation) -> void:
	# Remember how the clip was imported so turning looping off restores it.
	if not anim.has_meta(&"sandbox_import_loop"):
		anim.set_meta(&"sandbox_import_loop", anim.loop_mode)
	if looping:
		if anim.loop_mode == Animation.LOOP_NONE:
			anim.loop_mode = Animation.LOOP_LINEAR
	else:
		anim.loop_mode = Animation.LOOP_NONE


func _current_index() -> int:
	var selected := clip_list.get_selected_items()
	return selected[0] if not selected.is_empty() else -1


func _toggle_play() -> void:
	if player == null:
		return
	if player.is_playing():
		player.pause()
	else:
		if player.current_animation == &"" or (not looping and player.current_animation_position >= player.current_animation_length - 0.001):
			_play_clip(maxi(_current_index(), 0), false)
		else:
			player.play()
	_update_play_button()


func _step(frames: int) -> void:
	if player == null or player.assigned_animation == &"":
		return
	if player.is_playing():
		player.pause()
	var anim := player.get_animation(player.assigned_animation)
	var t := player.current_animation_position + frames / STEP_FPS
	t = fposmod(t, anim.length) if looping else clampf(t, 0.0, anim.length)
	player.seek(t, true)
	_update_play_button()


func _frame_character() -> void:
	if character == null:
		return
	var box := AABB()
	var first := true
	for mesh: MeshInstance3D in character.find_children("*", "MeshInstance3D", true, false):
		if not mesh.is_visible_in_tree() or mesh.mesh == null:
			continue
		var world := mesh.global_transform * mesh.get_aabb()
		box = world if first else box.merge(world)
		first = false
	if first:
		box = AABB(Vector3(-0.5, 0, -0.5), Vector3(1, 1.8, 1))
	pivot = box.get_center()
	var fit := maxf(box.size.y, maxf(box.size.x, box.size.z) * 0.7)
	distance = fit * 0.5 / tan(deg_to_rad(camera.fov) * 0.5) * 1.35
	camera.size = fit * 1.3
	_update_camera()


func _apply_yaw() -> void:
	if character != null:
		character.rotation_degrees.y = yaw_degrees


# --- Camera ------------------------------------------------------------------

func _update_camera() -> void:
	orbit_pitch = clampf(orbit_pitch, deg_to_rad(-85.0), deg_to_rad(60.0))
	distance = clampf(distance, 0.3, 80.0)
	var dir := Vector3(sin(orbit_yaw) * cos(orbit_pitch), -sin(orbit_pitch), cos(orbit_yaw) * cos(orbit_pitch))
	camera.global_position = pivot + dir * distance
	camera.look_at(pivot, Vector3.UP)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		match button.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				if button.pressed:
					_zoom(0.9)
			MOUSE_BUTTON_WHEEL_DOWN:
				if button.pressed:
					_zoom(1.0 / 0.9)
			MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE:
				_dragging = button.button_index if button.pressed else 0
	elif event is InputEventMouseMotion and _dragging != 0:
		var motion := event as InputEventMouseMotion
		if _dragging == MOUSE_BUTTON_MIDDLE or motion.shift_pressed:
			var pan_scale := distance * 0.0016 if camera.projection == Camera3D.PROJECTION_PERSPECTIVE else camera.size * 0.0016
			pivot += (-camera.global_basis.x * motion.relative.x + camera.global_basis.y * motion.relative.y) * pan_scale
		else:
			orbit_yaw -= motion.relative.x * 0.006
			orbit_pitch += motion.relative.y * 0.006
		_update_camera()
	elif event is InputEventKey and event.pressed and not event.echo:
		match (event as InputEventKey).keycode:
			KEY_SPACE:
				_toggle_play()
			KEY_LEFT:
				_step(-1)
			KEY_RIGHT:
				_step(1)
			KEY_UP:
				_play_clip(maxi(_current_index() - 1, 0))
			KEY_DOWN:
				_play_clip(mini(_current_index() + 1, clips.size() - 1))
			KEY_R:
				_play_clip(maxi(_current_index(), 0), false)
			KEY_F:
				_frame_character()
			KEY_L:
				_apply_lighting(Lighting.NORMAL if lighting == Lighting.STUDIO else Lighting.STUDIO)
			KEY_T:
				turntable_check.button_pressed = not turntable_check.button_pressed
			KEY_G:
				grid_check.button_pressed = not grid_check.button_pressed
			KEY_O:
				ortho_check.button_pressed = not ortho_check.button_pressed
			_:
				return
		get_viewport().set_input_as_handled()


func _zoom(factor: float) -> void:
	distance *= factor
	camera.size = clampf(camera.size * factor, 0.3, 80.0)
	_update_camera()


func _process(delta: float) -> void:
	if turntable:
		yaw_degrees = wrapf(yaw_degrees + turntable_speed * delta, -180.0, 180.0)
		yaw_slider.set_value_no_signal(yaw_degrees)
		_apply_yaw()
	if player != null and player.assigned_animation != &"":
		timeline.set_value_no_signal(player.current_animation_position)
		time_label.text = "%.2f / %.2f s   frame %d" % [player.current_animation_position, player.current_animation_length, roundi(player.current_animation_position * STEP_FPS)]
		if not player.is_playing() and play_button.text != "Play":
			_update_play_button()


# --- UI ----------------------------------------------------------------------

func _build_ui() -> void:
	ui.name = "Sandbox UI"
	add_child(ui)
	var panel := PanelContainer.new()
	panel.position = Vector2(12, 12)
	panel.custom_minimum_size = Vector2(300, 0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.08, 0.1, 0.82)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(10)
	panel.add_theme_stylebox_override("panel", style)
	ui.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	panel.add_child(column)

	var title := Label.new()
	title.text = "Animation Sandbox"
	title.add_theme_font_size_override("font_size", 18)
	column.add_child(title)

	column.add_child(_caption("Character"))
	character_pick.item_selected.connect(func(i: int) -> void: _load_character(character_pick.get_item_metadata(i)))
	column.add_child(character_pick)

	column.add_child(_caption("Clips"))
	clip_list.custom_minimum_size = Vector2(0, 170)
	clip_list.item_selected.connect(func(i: int) -> void: _play_clip(i))
	column.add_child(clip_list)
	column.add_child(info_label)
	info_label.add_theme_color_override("font_color", Color(0.65, 0.65, 0.7))

	var transport := HBoxContainer.new()
	var back := Button.new()
	back.text = "<"
	back.tooltip_text = "Step back one frame (Left)"
	back.pressed.connect(_step.bind(-1))
	play_button.custom_minimum_size = Vector2(70, 0)
	play_button.pressed.connect(_toggle_play)
	var forward := Button.new()
	forward.text = ">"
	forward.tooltip_text = "Step forward one frame (Right)"
	forward.pressed.connect(_step.bind(1))
	var restart := Button.new()
	restart.text = "Restart"
	restart.pressed.connect(func() -> void: _play_clip(maxi(_current_index(), 0), false))
	loop_check.text = "Loop"
	loop_check.button_pressed = looping
	loop_check.toggled.connect(func(on: bool) -> void:
		looping = on
		if player != null and player.assigned_animation != &"":
			_apply_loop(player.get_animation(player.assigned_animation)))
	for control in [back, play_button, forward, restart, loop_check]:
		transport.add_child(control)
	column.add_child(transport)

	timeline.step = 0.0
	timeline.value_changed.connect(func(t: float) -> void:
		if player != null and player.assigned_animation != &"":
			if player.is_playing():
				player.pause()
			player.seek(t, true)
			_update_play_button())
	column.add_child(timeline)
	column.add_child(time_label)

	_slider_row(column, "Speed", speed_slider, speed_label, 0.05, 2.0, 1.0, func(v: float) -> void:
		if player != null:
			player.speed_scale = v
		speed_label.text = "%.2fx" % v)
	_slider_row(column, "Blend", blend_slider, blend_label, 0.0, 1.0, blend_time, func(v: float) -> void:
		blend_time = v
		blend_label.text = "%.2fs" % v)

	column.add_child(HSeparator.new())
	column.add_child(_caption("Lighting (L)"))
	lighting_pick.add_item("Studio", Lighting.STUDIO)
	lighting_pick.add_item("Normal (daylight)", Lighting.NORMAL)
	lighting_pick.item_selected.connect(func(i: int) -> void: _apply_lighting(i))
	column.add_child(lighting_pick)

	var yaw_label := Label.new()
	_slider_row(column, "Facing", yaw_slider, yaw_label, -180.0, 180.0, yaw_degrees, func(v: float) -> void:
		yaw_degrees = v
		yaw_label.text = "%d°" % roundi(v)
		_apply_yaw())

	var toggles := HBoxContainer.new()
	turntable_check.text = "Turntable"
	turntable_check.toggled.connect(func(on: bool) -> void: turntable = on)
	grid_check.text = "Grid"
	grid_check.button_pressed = true
	grid_check.toggled.connect(func(on: bool) -> void: floor_material.set_shader_parameter("grid_strength", 0.7 if on else 0.0))
	ortho_check.text = "Ortho"
	ortho_check.toggled.connect(func(on: bool) -> void:
		camera.projection = Camera3D.PROJECTION_ORTHOGONAL if on else Camera3D.PROJECTION_PERSPECTIVE)
	var frame := Button.new()
	frame.text = "Frame (F)"
	frame.pressed.connect(_frame_character)
	for control in [turntable_check, grid_check, ortho_check, frame]:
		toggles.add_child(control)
	column.add_child(toggles)

	var help := Label.new()
	help.text = "Drag: orbit   Middle/Shift drag: pan   Wheel: zoom\nSpace play/pause   Left/Right step   Up/Down clip\nR restart   T turntable   G grid   O ortho"
	help.add_theme_font_size_override("font_size", 11)
	help.add_theme_color_override("font_color", Color(0.6, 0.6, 0.66))
	column.add_child(help)

	# Keep keyboard shortcuts for the scene, not for whichever control has focus.
	var unfocused: Array = column.find_children("*", "BaseButton", true, false)
	unfocused.append_array([clip_list, timeline, speed_slider, blend_slider, yaw_slider])
	for control in unfocused:
		(control as Control).focus_mode = Control.FOCUS_NONE
	_update_play_button()


func _caption(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_color_override("font_color", Color(0.75, 0.75, 0.8))
	return label


func _slider_row(parent: Control, text: String, slider: HSlider, value_label: Label, low: float, high: float, start: float, changed: Callable) -> void:
	var row := HBoxContainer.new()
	var name_label := Label.new()
	name_label.text = text
	name_label.custom_minimum_size = Vector2(52, 0)
	slider.min_value = low
	slider.max_value = high
	slider.step = 0.01
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	value_label.custom_minimum_size = Vector2(48, 0)
	slider.value_changed.connect(changed)
	row.add_child(name_label)
	row.add_child(slider)
	row.add_child(value_label)
	parent.add_child(row)
	slider.value = start
	changed.call(start)


func _update_play_button() -> void:
	play_button.text = "Pause" if player != null and player.is_playing() else "Play"
