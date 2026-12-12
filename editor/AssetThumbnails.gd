extends Node
class_name VaelmoraAssetThumbnails

# Offscreen prop thumbnail renderer for Construction Mode. One reusable SubViewport owns a
# dedicated World3D, so a preview can never touch the live physics space, and results are
# mirrored to user://dev_thumbnails so a second launch renders nothing at all. Pure runtime
# GDScript: add this node to any running scene, no editor required.

signal thumbnail_ready(path: String, texture: Texture2D)

const CACHE_FOLDER := "user://dev_thumbnails"
const DEFAULT_SIZE := 128
# Vertical field of view the fit maths uses; the target is square so one angle is enough.
const FIT_FOV := 40.0
# Head-room multiplier so glowing caps and antlers never clip the frame edge.
const FIT_MARGIN := 1.15
# 3/4 hero angle: slightly above, off to one side, so silhouettes read at 128 px.
const FIT_VIEW := Vector3(0.62, 0.42, 0.85)
const MIN_RADIUS := 0.2
# An offscreen target can hand back an empty image on the frame a prop was just added.
const MAX_RENDER_TRIES := 3
const MAX_SIDE := 1024
const MIN_SIDE := 16
# Basin sky from basin_sculpt.tscn, reused so previews match the level's mood.
const BACKDROP := Color(0.062745, 0.078431, 0.098039, 1.0)
const AMBIENT_COLOR := Color(0.78, 0.8, 0.82, 1.0)
const AMBIENT_ENERGY := 1.1
const PLACEHOLDER_BASE := Color(0.09, 0.10, 0.12, 1.0)
const PLACEHOLDER_FAIL := Color(0.13, 0.09, 0.09, 1.0)
const PLACEHOLDER_INK := Color(0.26, 0.30, 0.35, 1.0)

var _viewport: SubViewport
var _world: World3D
var _camera: Camera3D
var _key: DirectionalLight3D
var _fill: OmniLight3D
var _stage_root: Node3D
var _rig_root: Node3D
var _environment: Environment
var _queue: Array[Dictionary] = []
var _waiting := {}
var _active: Dictionary
var _textures := {}
var _broken := {}
var _scenes := {}
var _placeholders := {}
var _budget_us := 0
var _rigged := false
var _isolated := false
var _warned_isolation := false
# Set once a read-back comes back empty, so later jobs stop spending retry frames drawing nothing.
var _blind := false

func _ready() -> void:
	# Dev furniture has to keep working while the basin is paused.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_blind = DisplayServer.get_name() == "headless"
	_rig()
	set_process(true)


func _exit_tree() -> void:
	if not _active.is_empty():
		_enqueue(String(_active.path), int(_active.size))
		_active = {}

# Public contract ------------------------------------------------------------

# Cached texture when we have one, an enqueued job plus a placeholder otherwise. Never null.
func thumbnail_for(path: String, size: int = DEFAULT_SIZE) -> Texture2D:
	_rig()
	var side := _side(size)
	var key := _key_for(path, side)
	var cached := _textures.get(key) as Texture2D
	if cached != null:
		return cached
	var stored := _read_disk(path, side)
	if stored != null:
		_textures[key] = stored
		return stored
	if _broken.has(key):
		return _placeholder(side, true)
	_enqueue(path, side)
	return _placeholder(side, false)


func has_cached(path: String, size: int = DEFAULT_SIZE) -> bool:
	_rig()
	var side := _side(size)
	if _textures.has(_key_for(path, side)):
		return true
	return _disk_is_fresh(path, side)


# Queue-only: the caller wants previews soon, not this frame's whole budget.
func prime(paths: PackedStringArray, size: int = DEFAULT_SIZE) -> void:
	_rig()
	var side := _side(size)
	for path in paths:
		_enqueue(path, side)


# 0 (default) means exactly one rendered preview per frame. Anything larger lets the
# staging and read-back work pipeline until the microsecond cap is spent.
func set_budget_per_frame(microseconds: int) -> void:
	_budget_us = maxi(0, microseconds)

# Frame loop -----------------------------------------------------------------

func _process(_delta: float) -> void:
	if not _rigged:
		return
	var deadline := Time.get_ticks_usec() + _budget_us
	if not _active.is_empty():
		if _finish(_active):
			_active = {}
		else:
			# Render retry outstanding: the staged prop has to stay put.
			return
	# The viewport renders once per frame, so one staged job per frame is the hard ceiling;
	# dead asset paths resolve on the spot and never burn a frame.
	while not _queue.is_empty():
		var job: Dictionary = _queue.pop_front()
		_waiting.erase(_key_for(String(job.path), int(job.size)))
		if _stage(job):
			_active = job
			_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
			break
		if _budget_us > 0 and Time.get_ticks_usec() >= deadline:
			break
	if _queue.is_empty() and _active.is_empty():
		set_process(false)

# Rig ------------------------------------------------------------------------

func _rig() -> void:
	if _rigged or _viewport != null:
		_isolated = _check_isolation()
		return
	_world = World3D.new()
	_world.resource_name = "ThumbnailWorld"
	_viewport = SubViewport.new()
	_viewport.name = "ThumbnailViewport"
	# A dedicated World3D we hold a reference to: neither the level's world nor its physics
	# space can see anything drawn here. own_world_3d stays false on purpose - that flag
	# duplicates whatever world_3d holds, and a plain handover is what we want.
	_viewport.world_3d = _world
	_viewport.size = Vector2i(DEFAULT_SIZE, DEFAULT_SIZE)
	# Offscreen targets never satisfy "when visible", so the mode is driven per job.
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_viewport.transparent_bg = false
	_viewport.gui_disable_input = true
	_viewport.handle_input_locally = true
	_viewport.physics_object_picking = false
	# gl_compatibility cannot MSAA a render target; keep it disabled or read-back fails.
	_viewport.msaa_3d = Viewport.MSAA_DISABLED
	add_child(_viewport)

	# Everything the preview needs lives under one static rig node; only props come and go
	# from _stage_root, so clearing a preview never disturbs the camera or the lights.
	_rig_root = Node3D.new()
	_rig_root.name = "PreviewRig"
	_viewport.add_child(_rig_root)

	_stage_root = Node3D.new()
	_stage_root.name = "PreviewStage"
	_viewport.add_child(_stage_root)

	_camera = Camera3D.new()
	_camera.name = "PreviewCamera"
	_camera.projection = Camera3D.PROJECTION_PERSPECTIVE
	_camera.fov = FIT_FOV
	_camera.current = true
	_camera.cull_mask = 0xFFFFFFFF
	_rig_root.add_child(_camera)

	var world_env := WorldEnvironment.new()
	world_env.name = "PreviewEnvironment"
	_environment = Environment.new()
	_environment.background_mode = Environment.BG_COLOR
	_environment.background_color = BACKDROP
	_environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_environment.ambient_light_color = AMBIENT_COLOR
	_environment.ambient_light_energy = AMBIENT_ENERGY
	_environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	_environment.glow_enabled = false
	_environment.fog_enabled = false
	_environment.sdfgi_enabled = false
	world_env.environment = _environment
	_rig_root.add_child(world_env)

	_key = DirectionalLight3D.new()
	_key.name = "KeyLight"
	_key.light_energy = 1.0
	_key.shadow_enabled = false
	_rig_root.add_child(_key)
	_key.rotation_degrees = Vector3(-52.0, 34.0, 0.0)

	_fill = OmniLight3D.new()
	_fill.name = "FillLight"
	_fill.light_energy = 1.0
	_fill.shadow_enabled = false
	_fill.omni_attenuation = 1.0
	_rig_root.add_child(_fill)

	_rigged = true
	_isolated = _check_isolation()


func _check_isolation() -> bool:
	if _viewport == null or _stage_root == null or not is_inside_tree():
		return false
	if not _viewport.is_inside_tree():
		return false
	var preview := _viewport.get_world_3d()
	if preview == null:
		return false
	# Measured, not assumed: the stage must sit in the preview world and that world must
	# not be the one the live game renders and simulates in.
	if preview != _stage_root.get_world_3d():
		return false
	if _rig_root != null and preview != _rig_root.get_world_3d():
		return false
	var window := get_tree().root
	if window == null:
		return false
	return preview != window.get_world_3d()

# Job machinery ----------------------------------------------------------------

func _enqueue(path: String, side: int) -> void:
	if path.is_empty():
		return
	var key := _key_for(path, side)
	if _textures.has(key) or _broken.has(key) or _waiting.has(key):
		return
	_waiting[key] = true
	_queue.append({"path": path, "size": side})
	set_process(true)


# Stages one preview and reports whether the viewport has something to render. A missing
# or unreadable scene resolves straight away, so broken paths never cost a frame.
func _stage(job: Dictionary) -> bool:
	var path := String(job.path)
	var side := int(job.size)
	# A headless run has no renderer, so a job settles at once instead of burning
	# a retry cycle per asset; the cache on disk still wins when there is one.
	if _blind:
		_resolve(path, side, null)
		return false
	_clear_stage()
	var packed := _load(path)
	if packed == null:
		_resolve(path, side, null)
		return false
	var prop := packed.instantiate()
	if prop == null:
		_resolve(path, side, null)
		return false
	_silence(prop)
	_stage_root.add_child(prop)
	_isolated = _check_isolation()
	if not _isolated and not _warned_isolation:
		_warned_isolation = true
		push_warning("AssetThumbnails: preview world is not isolated from the live one; collision nodes are stripped by hand instead.")
	_frame(prop, side)
	return true


# Reads back the frame the viewport drew. Returns false when the target came back empty and
# another draw pass was requested, true once the job is settled either way.
func _finish(job: Dictionary) -> bool:
	var path := String(job.path)
	var side := int(job.size)
	var image := _grab()
	if image == null:
		var tries := int(job.get("tries", 0)) + 1
		if tries < MAX_RENDER_TRIES:
			job["tries"] = tries
			_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
			return false
	_clear_stage()
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if image == null:
		_blind = true
		_resolve(path, side, null)
		return true
	_write_png(image, path, side)
	var texture := ImageTexture.create_from_image(image)
	_resolve(path, side, texture)
	return true


func _grab() -> Image:
	var target := _viewport.get_texture()
	if target == null:
		return null
	var image := target.get_image()
	if image == null or image.is_empty():
		return null
	if image.get_format() != Image.FORMAT_RGBA8:
		image.convert(Image.FORMAT_RGBA8)
	return image


func _write_png(image: Image, path: String, side: int) -> void:
	_ensure_folder()
	var file := _cache_file(path, side)
	var err := image.save_png(file)
	if err != OK:
		push_warning("AssetThumbnails: could not write %s (%s)" % [file, error_string(err)])


func _resolve(path: String, side: int, texture: Texture2D) -> void:
	var key := _key_for(path, side)
	_waiting.erase(key)
	var result := texture
	if result == null:
		_broken[key] = true
		result = _placeholder(side, true)
	else:
		_textures[key] = result
	thumbnail_ready.emit(path, result)
	if _queue.is_empty() and _active.is_empty():
		set_process(false)


# Framing ----------------------------------------------------------------------

func _frame(prop: Node, side: int) -> void:
	_viewport.size = Vector2i(side, side)
	var box := _union(prop)
	var center := box.get_center()
	var radius := maxf(MIN_RADIUS, (box.size * 0.5).length())
	var distance := radius / sin(deg_to_rad(FIT_FOV * 0.5)) * FIT_MARGIN
	var eye := center + FIT_VIEW.normalized() * distance
	_camera.position = eye
	_camera.look_at_from_position(eye, center, Vector3.UP)
	_camera.near = maxf(0.01, distance - radius * 2.0)
	_camera.far = distance + radius * 3.0 + 10.0
	_key.global_position = center + Vector3(0.4, 1.0, 0.55) * (radius * 4.0)
	_fill.global_position = center + FIT_VIEW.normalized() * (radius * 1.4)
	_fill.omni_range = maxf(1.0, distance * 2.5)
	_fill.light_energy = clampf(radius * radius * 4.0, 0.6, 400.0)

# Imported props carry StaticBody3D + PropCollision shapes (import_prop_collision.gd), so
# every collider under a preview is neutralised even though its world is already private.
func _silence(node: Node) -> void:
	var object := node as CollisionObject3D
	if object != null:
		object.collision_layer = 0
		object.collision_mask = 0
		node.process_mode = Node.PROCESS_MODE_DISABLED
		var body := node as PhysicsBody3D
		if body != null:
			var rigid := node as RigidBody3D
			if rigid != null:
				rigid.freeze = true
		var area := node as Area3D
		if area != null:
			area.monitoring = false
			area.monitorable = false
	var shape := node as CollisionShape3D
	if shape != null:
		shape.disabled = true
	var gpu := node as GPUParticles3D
	if gpu != null:
		gpu.emitting = false
	var cpu := node as CPUParticles3D
	if cpu != null:
		cpu.emitting = false
	for child in node.get_children():
		_silence(child)


func _clear_stage() -> void:
	if _stage_root == null:
		return
	for child in _stage_root.get_children():
		_stage_root.remove_child(child)
		child.free()

# Cache ------------------------------------------------------------------------

func _cache_file(path: String, side: int) -> String:
	return CACHE_FOLDER.path_join("%s_%d.png" % [path.sha256_text(), side])


func _ensure_folder() -> void:
	DirAccess.make_dir_recursive_absolute(CACHE_FOLDER)


# A cached PNG only counts when the source .glb has not been re-exported since it was
# written. In an exported build the .glb itself is absent, so the cache always wins.
func _disk_is_fresh(path: String, side: int) -> bool:
	var file := _cache_file(path, side)
	if not FileAccess.file_exists(file):
		return false
	var written := FileAccess.get_modified_time(file)
	if written <= 0:
		return false
	if not FileAccess.file_exists(path):
		return true
	var modified := FileAccess.get_modified_time(path)
	if modified <= 0:
		return true
	return modified <= written


func _read_disk(path: String, side: int) -> Texture2D:
	if not _disk_is_fresh(path, side):
		return null
	var image := Image.load_from_file(_cache_file(path, side))
	if image == null or image.is_empty():
		return null
	if image.get_width() != side or image.get_height() != side:
		image.resize(side, side, Image.INTERPOLATE_LANCZOS)
	return ImageTexture.create_from_image(image)

# Placeholders -----------------------------------------------------------------

func _placeholder(side: int, failed: bool) -> Texture2D:
	var marker := ("fail_%d" % side) if failed else ("draw_%d" % side)
	if _placeholders.has(marker):
		var cached := _placeholders[marker] as Texture2D
		if cached != null:
			return cached
	var image := Image.create_empty(side, side, false, Image.FORMAT_RGBA8)
	var base := PLACEHOLDER_FAIL if failed else PLACEHOLDER_BASE
	image.fill(base)
	var hatch := maxi(4, side / 6)
	for y in side:
		for x in side:
			var frame := x < 2 or y < 2 or x >= side - 2 or y >= side - 2
			var streak := (x + y) % hatch < 2
			if frame or streak:
				image.set_pixel(x, y, PLACEHOLDER_INK)
	var texture := ImageTexture.create_from_image(image)
	_placeholders[marker] = texture
	return texture

# Shared helpers ---------------------------------------------------------------

func _load(path: String) -> PackedScene:
	if not _scenes.has(path):
		var loaded: PackedScene = null
		if ResourceLoader.exists(path):
			loaded = ResourceLoader.load(path, "PackedScene", ResourceLoader.CACHE_MODE_REUSE) as PackedScene
		_scenes[path] = loaded
	return _scenes[path] as PackedScene


func _key_for(path: String, side: int) -> String:
	return "%s|%d" % [path, side]


func _side(size: int) -> int:
	return clampi(size, MIN_SIDE, MAX_SIDE)

# Union of every MeshInstance3D under the instance root, in that root's local space, so
# a scaled-up glTF still frames correctly.
func _union(root: Node) -> AABB:
	var out := AABB()
	var found := false
	var stack: Array = [[root, Transform3D.IDENTITY]]
	while not stack.is_empty():
		var item: Array = stack.pop_back()
		var node: Node = item[0]
		var at: Transform3D = item[1]
		if node != root and node is Node3D:
			at = at * (node as Node3D).transform
		var instance := node as MeshInstance3D
		if instance != null and instance.mesh != null:
			var local := instance.custom_aabb
			if local.size.length() <= 0.0:
				local = instance.mesh.get_aabb()
			for corner in 8:
				var point := local.position + Vector3(float(corner & 1) * local.size.x, float(corner >> 1 & 1) * local.size.y, float(corner >> 2 & 1) * local.size.z)
				var placed := at * point
				var point_box := AABB(placed, Vector3.ZERO)
				out = point_box if not found else out.merge(point_box)
			found = true
		for child in node.get_children():
			stack.append([child, at])
	if not found:
		return AABB(Vector3(-MIN_RADIUS, -MIN_RADIUS, -MIN_RADIUS), Vector3.ONE * MIN_RADIUS * 2.0)
	return out
