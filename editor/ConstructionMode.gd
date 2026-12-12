extends Node
class_name VaelmoraConstructionMode

# Orchestrates the developer-only Construction Mode: it owns the construction
# camera, the prop registry and the undo stack, and it is the only editor file
# that talks to the gameplay systems. The level scripts never learn this file
# exists, and every change it makes is reversible.
signal state_changed(next: int)
signal notice(text: String)
signal selection_changed(uids: Array[String])
signal cursor_updated(info: Dictionary)

enum State { OFF, CONSTRUCTION, PLAYTEST }
enum Tool { SELECT, PLACE, SCATTER, ERASE }
enum Drag { NONE, MOVE, ROTATE, SCALE }

# Subtrees that are terrain rather than content. Their collision is the surface a
# prop is meant to touch, so it must never read as an interpenetration.
const GROUND_NAMES := ["Terrain", "Terrain3D", "Perimeter Crags", "Fractured Shale", "Spore Field", "Atmosphere", "Survey Camera", "Walker Cutaway", "Environment"]
const ENTRANCE_HINTS := ["lantern", "entrance", "spawn", "door", "gate"]
const KEEPOUT_RADIUS := 7.0
const TOOL_NAMES := ["Select", "Place", "Scatter", "Erase"]
# Arrow-key step when snapping is off; a held arrow repeats it, so the nudge stays
# small enough to fine-tune a prop that is already 0.05 m from where it should be.
const NUDGE := 0.25

var state: State = State.OFF
var tool: Tool = Tool.PLACE
var level: Node
var bridge: VaelmoraTerrainBridge
var factory: VaelmoraPropFactory
var commands: VaelmoraCommandStack
var runtime: VaelmoraRuntimeBridge
var store: VaelmoraLayoutStore
var tuner: VaelmoraEnvironmentTuner
var library: VaelmoraAssetLibrary
var scatter: VaelmoraScatterBrush
var layout: VaelmoraDevLayout
var rig: VaelmoraDevCamera
var preview: VaelmoraPlacementPreview
var thumbnails: VaelmoraAssetThumbnails
var ui: VaelmoraEditorUI

var selection: Array[String] = []
var current_asset := ""
var yaw := 0.0
var cursor := {}
var ground_ids: Dictionary = {}
var drag: Drag = Drag.NONE
var drag_point := Vector3.INF
var drag_before := {}
var built := false
# The scatter recipe kept as a plain dictionary so the panel can read and write it
# without owning a Params instance; the brush expands it on each use.
var scatter_params := {}

var snap_enabled := true
var snap_step := 2.0
var align_normals := true
var elevation := 0.0
var force_invalid := false
var show_grid := true
var show_keepout := true
var show_spacing := true
var show_normals := false
var fog_preview := false
var debug_mode := 0


func _ready() -> void:
	# Editing must keep running while every gameplay system is parked, and while
	# the tree is paused, so the mode opts out of both.
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)
	set_process_unhandled_input(false)
	set_process_unhandled_key_input(false)


func toggle() -> void:
	match state:
		State.OFF:
			enter()
		State.CONSTRUCTION:
			exit()
		State.PLAYTEST:
			stop_playtest()


func enter() -> void:
	if not built:
		_build()
	if level == null or not is_instance_valid(level):
		push_warning("Construction Mode: no level is loaded.")
		return
	state = State.CONSTRUCTION
	runtime.bind(level)
	runtime.freeze()
	bridge.bind(level)
	bridge.occupied = _spacing_clear
	bridge.keepout_lookup = _keepout_reason
	factory.bind(level, bridge)
	store.bind_level(level)
	tuner.bind(level)
	_tag_ground()
	var loaded := store.load_layout()
	if loaded == null:
		loaded = VaelmoraDevLayout.new()
		loaded.level_scene = level.scene_file_path
	layout = loaded
	_merge_keepout()
	var report := store.apply(layout, factory, level)
	_register_authored_props()
	tuner.apply(layout.environment)
	commands.clear()
	selection.clear()
	current_asset = ""
	yaw = 0.0
	elevation = 0.0
	preview.cleanup()
	ui.show_panel(true)
	rig.enter(_anchor(), runtime.survey_camera, true)
	ui.prime(library, thumbnails)
	_routing(true)
	notice.emit("Construction Mode   %d placed, %d overridden, %d unavailable" % [report.placed, report.adopted, report.missing])
	state_changed.emit(state)


func exit() -> void:
	if state == State.PLAYTEST:
		stop_playtest()
	if state == State.OFF:
		return
	drag = Drag.NONE
	selection.clear()
	preview.cleanup()
	ui.show_panel(false)
	if fog_preview:
		_set_fog_preview(false)
	rig.restore_source()
	tuner.restore()
	runtime.resume()
	_apply_debug(0)
	_routing(false)
	state = State.OFF
	state_changed.emit(state)
	notice.emit("Construction Mode closed   player camera and simulation restored")


func start_playtest() -> void:
	if state != State.CONSTRUCTION:
		return
	var anchor := _playtest_anchor()
	selection.clear()
	preview.cleanup()
	drag = Drag.NONE
	ui.show_panel(false)
	rig.exit()
	if not runtime.begin_playtest(anchor):
		notice.emit("Playtest needs the walker in the level.")
		ui.show_panel(true)
		rig.make_current()
		return
	_apply_debug(0)
	state = State.PLAYTEST
	state_changed.emit(state)
	notice.emit("Playtest   F5 or F2 returns with every unsaved edit intact")


func stop_playtest() -> void:
	runtime.end_playtest()
	rig.make_current()
	ui.show_panel(true)
	state = State.CONSTRUCTION
	state_changed.emit(state)
	notice.emit("Back in Construction Mode   unsaved placements are intact")


func _build() -> void:
	built = true
	bridge = VaelmoraTerrainBridge.new()
	factory = VaelmoraPropFactory.new()
	commands = VaelmoraCommandStack.new()
	runtime = VaelmoraRuntimeBridge.new()
	store = VaelmoraLayoutStore.new()
	tuner = VaelmoraEnvironmentTuner.new()
	library = VaelmoraAssetLibrary.new()
	scatter = VaelmoraScatterBrush.new()
	scatter.height_at = _height_at
	scatter.slope_at = _slope_at
	scatter.blocked_at = _blocked_at
	scatter.keepout_at = _keepout_at
	scatter.noise_at = _noise_at
	level = _resolve_level()
	rig = VaelmoraDevCamera.new()
	rig.name = "Construction Rig"
	add_child(rig)
	rig.camera_changed.connect(_on_camera_changed)
	preview = VaelmoraPlacementPreview.new()
	preview.name = "Placement Preview"
	add_child(preview)
	preview.height_probe = _height_at
	thumbnails = VaelmoraAssetThumbnails.new()
	thumbnails.name = "Asset Thumbnails"
	add_child(thumbnails)
	library.scan()
	ui = VaelmoraEditorUI.new()
	ui.name = "Editor UI"
	add_child(ui)
	ui.build(self, library, thumbnails)
	commands.changed.connect(func(): ui.refresh_status())


func _resolve_level() -> Node:
	# Anchored on a node only the level has, and searched rather than assumed, so
	# the level is found whether it is the current scene or parked beside it.
	var marker := get_tree().root.find_child("Spore Field", true, false)
	if marker != null and marker.get_parent() != null:
		return marker.get_parent()
	return get_tree().current_scene


func _routing(on: bool) -> void:
	set_process(on)
	set_process_unhandled_input(on)
	set_process_unhandled_key_input(on)


func _on_camera_changed(camera: Camera3D) -> void:
	if level == null or not is_instance_valid(level):
		return
	var terrain := level.get_node_or_null("Terrain3D") as Terrain3D
	if terrain:
		terrain.set_camera(camera)


func _anchor() -> Vector3:
	var focus := rig.ground_point()
	if focus.is_finite() and bridge.has_terrain():
		return Vector3(focus.x, bridge.height_at(focus), focus.z)
	return runtime.walker_position()


func _playtest_anchor() -> Vector3:
	for uid in selection:
		var node := factory.node_for(uid)
		if node != null and is_instance_valid(node):
			return node.global_position
	var focus := rig.ground_point()
	return Vector3(focus.x, 0.0, focus.z)


func _tag_ground() -> void:
	ground_ids.clear()
	for candidate in GROUND_NAMES:
		var node := level.get_node_or_null(NodePath(candidate))
		if node != null:
			ground_ids[node.get_instance_id()] = true
			for body in node.find_children("*", "PhysicsBody3D", true, false):
				ground_ids[body.get_instance_id()] = true


func _is_ground(node: Node) -> bool:
	var probe := node
	while probe != null and probe != level:
		if ground_ids.has(probe.get_instance_id()):
			return true
		probe = probe.get_parent()
	return false


# Hand-placed props become spacing and overlap references without becoming layout
# records: they are registered under their scene path and stay owned by the level.
func _register_authored_props() -> void:
	for mesh in level.find_children("*", "MeshInstance3D", true, false):
		if _is_ground(mesh) or factory.container.is_ancestor_of(mesh):
			continue
		var root := _authored_root(mesh)
		if root == null or root == level or not (root is Node3D):
			continue
		var uid := String(level.get_path_to(root))
		if uid.is_empty() or factory.nodes.has(uid) or factory.nodes.has(String(root.get_meta("dev_uid", ""))):
			continue
		factory.register(uid, root, null)


func _authored_root(node: Node) -> Node:
	var probe := node
	while probe != null and probe != level:
		var parent := probe.get_parent()
		if parent == null:
			return probe
		if parent == level or parent.get_parent() == level:
			return probe
		probe = parent
	return null


func _prop_uid(node: Node) -> String:
	if node == null:
		return ""
	var uid := bridge.uid_of(node)
	if not uid.is_empty():
		return uid
	if _is_ground(node):
		return ""
	var root := _authored_root(node)
	if root == null or root == level:
		return ""
	return String(level.get_path_to(root))


func _node_box(node: Node3D) -> AABB:
	# Measured from the live meshes so an authored prop needs no layout record to
	# get a correct selection outline.
	var combined := AABB()
	var inverse := node.global_transform.affine_inverse()
	for child in node.find_children("*", "MeshInstance3D", true, false):
		var instance := child as MeshInstance3D
		if instance == null or instance.mesh == null:
			continue
		var local := inverse * (instance.global_transform * instance.mesh.get_aabb())
		combined = local if not combined.has_volume() else combined.merge(local)
	return combined


func _spacing_clear(point: Vector3, radius: float, ignore_uid: String) -> bool:
	return not factory.spacing_blocked(point, radius, ignore_uid)


func _keepout_reason(point: Vector3, margin: float) -> String:
	return layout.keepout_hit(point, margin) if layout != null else ""


func _keepout_at(point: Vector3) -> bool:
	return not _keepout_reason(point, 0.0).is_empty()


func _blocked_at(point: Vector3, clearance: float) -> bool:
	return factory.spacing_blocked(point, maxf(clearance, 0.2))


func _height_at(point: Vector3) -> float:
	return bridge.height_at(point)


func _slope_at(point: Vector3) -> float:
	return bridge.slope_degrees_at(point)


func _noise_at(point: Vector2) -> float:
	# Relief drives the clumping, so scattered content gathers in the same hollows
	# the powder field already reads instead of an unrelated noise field.
	return clampf((bridge.height_at(Vector3(point.x, 0.0, point.y)) - 5.0) / 12.0, -1.0, 1.0)


func _derived_keepout() -> Array[Dictionary]:
	var zones: Array[Dictionary] = []
	for node in level.find_children("*", "Node3D", true, false):
		var label := String(node.name).to_lower()
		var matched := false
		for hint in ENTRANCE_HINTS:
			if label.contains(hint):
				matched = true
				break
		if matched:
			zones.append({"name": String(node.name), "position": node.global_position, "radius": KEEPOUT_RADIUS})
	return zones


# Dwelling entrances and the spawn corridor are protected in every session, so a
# saved layout cannot silently drop the routes the walker has to be able to use.
func _merge_keepout() -> void:
	for zone in _derived_keepout():
		var label := String(zone.get("name", ""))
		var known := false
		for saved in layout.keepout:
			if String(saved.get("name", "")) == label:
				known = true
				break
		if not known:
			layout.keepout.append(zone)


func _process(delta: float) -> void:
	if state != State.CONSTRUCTION:
		return
	rig.bounds = bridge.extents()
	rig.settle_onto_ground(bridge.height_at(rig.ground_point()), delta)
	var pointer := get_viewport().get_mouse_position()
	var picked := bridge.pick(pointer, rig.camera)
	var point: Vector3 = picked.get("point", Vector3.INF)
	cursor = {
		"point": point,
		"slope": float(picked.get("slope", 0.0)),
		"source": String(picked.get("source", "miss")),
		"uid": _prop_uid(picked.get("node")),
		"height": bridge.height_at(point) if point.is_finite() else 0.0,
		"region": bridge.region_of(point),
		"texel": bridge.texel_of(point),
		"over_ui": _over_ui(),
	}
	_draw_overlays(point)
	cursor_updated.emit(cursor)


func _draw_overlays(point: Vector3) -> void:
	if not point.is_finite():
		preview.set_asset("", factory)
		return
	match tool:
		Tool.PLACE:
			if current_asset.is_empty() or cursor.over_ui:
				preview.set_asset("", factory)
			else:
				preview.set_asset(current_asset, factory)
				var candidate := _candidate(point, yaw)
				preview.set_ghost_transform(candidate)
				preview.set_validity(evaluate(current_asset, candidate, ""))
		_:
			preview.set_asset("", factory)
	if show_grid:
		preview.draw_grid(rig.ground_point(), maxf(rig.view_size * 0.9, 24.0), snap_step if snap_enabled else 4.0)
	else:
		preview.show_grid = false
	preview.draw_selection(_selection_boxes())
	var rings: Array[Dictionary] = []
	if show_keepout:
		for zone in layout.keepout:
			rings.append({"position": zone.get("position", Vector3.INF), "radius": float(zone.get("radius", KEEPOUT_RADIUS)), "color": VaelmoraColorBible.KEPT_OUT})
	if show_spacing and tool == Tool.PLACE and not current_asset.is_empty():
		rings.append({"position": point, "radius": _spacing_of(current_asset), "color": VaelmoraColorBible.ACCENT_SECONDARY})
	preview.draw_circles(rings)
	var arrows: Array[Dictionary] = []
	if show_normals:
		arrows.append({"position": point, "direction": bridge.normal_at(point), "color": VaelmoraColorBible.WARNING})
	preview.draw_arrows(arrows)


func _over_ui() -> bool:
	return ui != null and ui.pointer_over_panel(get_viewport().get_mouse_position())


func _candidate(point: Vector3, spin: float) -> Transform3D:
	var target := bridge.snap(point, snap_step) if snap_enabled else point
	var placed := bridge.aligned_transform(target, spin, align_normals)
	return Transform3D(placed.basis, placed.origin + placed.basis.y * elevation)


func evaluate(path: String, transform: Transform3D, ignore_uid: String) -> int:
	var point := transform.origin
	if not point.is_finite() or not bridge.on_terrain(point):
		return VaelmoraPlacementPreview.Validity.OUT_OF_BOUNDS
	if bridge.slope_degrees_at(point) > _limit_of(path):
		return VaelmoraPlacementPreview.Validity.SLOPE
	if not _keepout_reason(point, 0.0).is_empty():
		return VaelmoraPlacementPreview.Validity.KEEPOUT
	if factory.spacing_blocked(point, _spacing_of(path), ignore_uid):
		return VaelmoraPlacementPreview.Validity.SPACING
	if not _prop_overlap(transform, factory.footprint_half(path), ignore_uid).is_empty():
		return VaelmoraPlacementPreview.Validity.OVERLAP
	return VaelmoraPlacementPreview.Validity.VALID


func _prop_overlap(transform: Transform3D, half: Vector3, ignore_uid: String) -> Array[Dictionary]:
	var hits: Array[Dictionary] = []
	for hit in factory.collider_overlap(transform, half * 0.7, ignore_uid):
		var node: Node = hit.get("node")
		if node == null or not is_instance_valid(node) or _is_ground(node):
			continue
		if _prop_uid(node) == ignore_uid:
			continue
		hits.append(hit)
	return hits


func _limit_of(path: String, category := -1) -> float:
	var entry := library.preferred_entry(path)
	if entry != null:
		return entry.default_max_slope_degrees
	return float(_placement_row(category if category >= 0 else _category_of(path))[0])


func _spacing_of(path: String, category := -1) -> float:
	var entry := library.preferred_entry(path)
	if entry != null:
		return entry.default_spacing_meters
	return float(_placement_row(category if category >= 0 else _category_of(path))[1])


func _placement_row(category: int) -> Array:
	return VaelmoraAssetLibrary.PLACEMENT.get(category, [30.0, 3.0])


func _category_of(path: String) -> int:
	var entry := library.preferred_entry(path)
	return entry.category if entry != null else VaelmoraAssetLibrary.Category.MISC_PROP


func _blocks_navigation(path: String) -> bool:
	var entry := library.preferred_entry(path)
	return entry.blocks_navigation if entry != null else false


func _selection_boxes() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for uid in selection:
		var node := factory.node_for(uid)
		if node == null or not is_instance_valid(node):
			continue
		var box := _node_box(node)
		if not box.has_volume():
			continue
		var entry := {"transform": node.global_transform * Transform3D(Basis.IDENTITY, box.get_center()), "half": box.size * 0.5}
		entry["color"] = VaelmoraColorBible.SELECTION if node.visible else VaelmoraColorBible.TEXT_MUTED
		out.append(entry)
	return out


func set_tool(next: Tool) -> void:
	tool = next
	drag = Drag.NONE
	preview.set_asset("", factory)
	notice.emit("%s tool" % TOOL_NAMES[next])


func set_asset(path: String) -> void:
	current_asset = path
	if not path.is_empty():
		tool = Tool.PLACE
		preview.set_asset(path, factory)


func set_option(key: String, value) -> void:
	match key:
		"snap":
			snap_enabled = bool(value)
		"snap_step":
			snap_step = clampf(float(value), 0.25, 20.0)
		"align":
			align_normals = bool(value)
		"elevation":
			elevation = clampf(float(value), -8.0, 24.0)
		"grid":
			show_grid = bool(value)
		"keepout":
			show_keepout = bool(value)
		"spacing":
			show_spacing = bool(value)
		"normals":
			show_normals = bool(value)
		"force":
			force_invalid = bool(value)
		"fog":
			_set_fog_preview(bool(value))
		"debug":
			_apply_debug(int(value))
		"view":
			rig.set_view(int(value))
		"zoom":
			rig.zoom_to(float(value))


# The other half of set_option: the panel builds its controls from live state instead
# of duplicating defaults, so a key press cannot leave a checkbox out of step.
func get_option(key: String):
	match key:
		"snap":
			return snap_enabled
		"snap_step":
			return snap_step
		"align":
			return align_normals
		"elevation":
			return elevation
		"grid":
			return show_grid
		"keepout":
			return show_keepout
		"spacing":
			return show_spacing
		"normals":
			return show_normals
		"force":
			return force_invalid
		"fog":
			return fog_preview
		"debug":
			return debug_mode
		"view":
			return int(rig.view)
		"zoom":
			return rig.view_size
	return null


func _apply_debug(mode: int) -> void:
	debug_mode = clampi(mode, 0, 2)
	var root := get_tree().root
	match debug_mode:
		0:
			root.debug_draw = Viewport.DEBUG_DRAW_DISABLED
		1:
			root.debug_draw = Viewport.DEBUG_DRAW_OVERDRAW
		_:
			root.debug_draw = Viewport.DEBUG_DRAW_WIREFRAME


# Fog is authored from the player's position, so previewing it while editing needs
# a proxy that follows the construction camera instead of the parked walker.
func _set_fog_preview(on: bool) -> void:
	fog_preview = on
	if not is_instance_valid(runtime.atmosphere):
		return
	if on:
		var anchor := Node3D.new()
		anchor.name = "Fog Anchor"
		rig.add_child(anchor)
		runtime.atmosphere.set("player", anchor)
		runtime.atmosphere.process_mode = Node.PROCESS_MODE_ALWAYS
		if runtime.fog_mesh:
			runtime.fog_mesh.visible = true
	else:
		var stale := rig.get_node_or_null("Fog Anchor")
		if stale:
			stale.free()
		runtime.atmosphere.set("player", runtime.walker)
		runtime.atmosphere.process_mode = Node.PROCESS_MODE_DISABLED
		if runtime.fog_mesh:
			runtime.fog_mesh.visible = false
	if runtime.atmosphere.has_method("apply_settings"):
		runtime.atmosphere.apply_settings()


func _unhandled_input(event: InputEvent) -> void:
	if state != State.CONSTRUCTION:
		return
	if event is InputEventMouseMotion:
		if drag != Drag.NONE:
			_drag(event as InputEventMouseMotion)
		return
	var button := event as InputEventMouseButton
	if button == null:
		return
	if button.button_index == MOUSE_BUTTON_LEFT:
		if button.pressed:
			if not _over_ui():
				_press()
		else:
			_release()
	elif button.button_index == MOUSE_BUTTON_RIGHT and button.pressed and not _over_ui():
		if drag != Drag.NONE:
			_release()
		elif not selection.is_empty():
			clear_selection()
		else:
			set_asset("")


func _unhandled_key_input(event: InputEvent) -> void:
	if state != State.CONSTRUCTION or not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if not key.pressed:
		return
	if key.ctrl_pressed or key.meta_pressed:
		match key.keycode:
			KEY_Z:
				if key.shift_pressed:
					redo()
				else:
					undo()
			KEY_Y:
				redo()
			KEY_D:
				duplicate_selection()
			KEY_S:
				save_layout()
			KEY_O:
				load_layout_now()
			KEY_G:
				set_option("snap", not snap_enabled)
		return
	match key.keycode:
		KEY_1:
			set_tool(Tool.SELECT)
		KEY_2:
			set_tool(Tool.PLACE)
		KEY_3:
			set_tool(Tool.SCATTER)
		KEY_4:
			set_tool(Tool.ERASE)
		KEY_UP:
			nudge(Vector3(0.0, 0.0, -_reach(key)), "nudge" if key.echo else "")
		KEY_DOWN:
			nudge(Vector3(0.0, 0.0, _reach(key)), "nudge" if key.echo else "")
		KEY_LEFT:
			nudge(Vector3(-_reach(key), 0.0, 0.0), "nudge" if key.echo else "")
		KEY_RIGHT:
			nudge(Vector3(_reach(key), 0.0, 0.0), "nudge" if key.echo else "")
		KEY_MINUS:
			scale_selection(1.0 / 1.1, "scale")
		KEY_EQUAL:
			scale_selection(1.1, "scale")
		KEY_COMMA:
			rotate_selection(-15.0 if not key.shift_pressed else -1.0, "rotate")
		KEY_PERIOD:
			rotate_selection(15.0 if not key.shift_pressed else 1.0, "rotate")
		KEY_BRACKETLEFT:
			raise_selection(-0.25 if not key.shift_pressed else -0.02, "elevation")
		KEY_BRACKETRIGHT:
			raise_selection(0.25 if not key.shift_pressed else 0.02, "elevation")
		KEY_H:
			toggle_visibility()
		KEY_ESCAPE:
			if drag != Drag.NONE:
				_restore(drag_before)
				drag = Drag.NONE
			else:
				clear_selection()
		KEY_SLASH:
			ui.toggle_legend()


func _reach(key: InputEventKey) -> float:
	if key.shift_pressed:
		return 0.05
	return snap_step if snap_enabled else NUDGE


func _press() -> void:
	var point: Vector3 = cursor.get("point", Vector3.INF)
	if not point.is_finite():
		return
	match tool:
		Tool.PLACE:
			if current_asset.is_empty():
				notice.emit("Pick an asset in the library, then click the terrain.")
				return
			var candidate := _candidate(point, yaw)
			var verdict := evaluate(current_asset, candidate, "")
			if verdict != VaelmoraPlacementPreview.Validity.VALID and not force_invalid:
				notice.emit("Blocked: %s" % preview.status_for(verdict))
				return
			place(candidate)
		Tool.SELECT:
			var uid := String(cursor.get("uid", ""))
			if uid.is_empty():
				clear_selection()
				return
			if key_shift_down():
				if selection.has(uid):
					selection.erase(uid)
				else:
					selection.append(uid)
				selection_changed.emit(selection)
				return
			if not selection.has(uid):
				select_uid(uid)
			drag = Drag.ROTATE if key_alt_down() else (Drag.SCALE if key_ctrl_down() else Drag.MOVE)
			drag_before = _snapshot(selection)
			drag_point = point
		Tool.SCATTER:
			scatter_at(point)
		Tool.ERASE:
			erase_at(point)


func key_shift_down() -> bool:
	return Input.is_key_pressed(KEY_SHIFT)


func key_alt_down() -> bool:
	return Input.is_key_pressed(KEY_ALT)


func key_ctrl_down() -> bool:
	return Input.is_key_pressed(KEY_CTRL)


func _release() -> void:
	if drag == Drag.NONE:
		return
	var label := String(["", "Move", "Rotate", "Scale"][drag])
	drag = Drag.NONE
	var after := _snapshot(selection)
	commands.run("%s %s" % [label, _describe(selection)], func(): _restore(after), func(): _restore(drag_before), "drag")
	drag_before = {}
	drag_point = Vector3.INF


func _drag(event: InputEventMouseMotion) -> void:
	match drag:
		Drag.MOVE:
			var point: Vector3 = cursor.get("point", Vector3.INF)
			if not point.is_finite():
				return
			var delta := point - drag_point
			for uid in drag_before:
				var from: Transform3D = drag_before[uid]
				var origin := from.origin + Vector3(delta.x, 0.0, delta.z)
				if snap_enabled:
					origin = bridge.snap(origin, snap_step)
				_apply(uid, _reseat(from, origin))
		Drag.ROTATE:
			rotate_selection(-event.relative.x * 0.4, "drag")
		Drag.SCALE:
			scale_selection(exp(event.relative.x * 0.004), "drag")


func place(transform: Transform3D) -> void:
	var record := VaelmoraPropRecord.new()
	record.origin = VaelmoraPropRecord.Origin.PLACED
	record.uid = layout.next_uid()
	record.scene_path = current_asset
	record.category = _category_of(current_asset)
	record.transform = transform
	record.placed_at = Time.get_datetime_string_from_system(false, true)
	record.note = "placed"
	layout.add_record(record)
	var records: Array[VaelmoraPropRecord] = [record]
	commands.run("Place %s" % record.display_name(), func(): _spawn_records(records), func(): _remove_records(records))


func scatter_at(center: Vector3) -> void:
	var params := scatter.params_from_dict(scatter_params)
	params.center = center
	if params.weight_table.is_empty():
		if current_asset.is_empty():
			notice.emit("Scatter needs an asset in its recipe.")
			return
		params.weight_table = [{"path": current_asset, "weight": 1.0}]
	var made := scatter.generate(params)
	if made.is_empty():
		notice.emit("Scatter placed nothing: every candidate failed a gate.")
		return
	var records: Array[VaelmoraPropRecord] = []
	for item in made:
		var record := VaelmoraPropRecord.new()
		record.origin = VaelmoraPropRecord.Origin.PLACED
		record.uid = layout.next_uid()
		record.scene_path = String(item.get("path", ""))
		record.category = _category_of(record.scene_path)
		var placed: Transform3D = item.get("transform", Transform3D.IDENTITY)
		var scale: Vector3 = item.get("scale", Vector3.ONE)
		record.transform = Transform3D(placed.basis * Basis.from_scale(scale), placed.origin)
		record.note = "scatter"
		records.append(record)
		layout.add_record(record)
	scatter_params = scatter.params_to_dict(params)
	commands.run("Scatter %d" % records.size(), func(): _spawn_records(records), func(): _remove_records(records))
	notice.emit("Scattered %d instances (seed %d)" % [records.size(), params.seed_value])


func scatter_preview_count(center: Vector3) -> int:
	var params := scatter.params_from_dict(scatter_params)
	params.center = center
	if params.weight_table.is_empty() and not current_asset.is_empty():
		params.weight_table = [{"path": current_asset, "weight": 1.0}]
	return scatter.coverage_estimate(params)


func erase_at(point: Vector3) -> void:
	var uid := String(cursor.get("uid", ""))
	if uid.is_empty():
		uid = factory.nearest(point, 1.5)
	if uid.is_empty():
		notice.emit("Nothing to erase under the cursor.")
		return
	delete_uid(uid)


func delete_uid(uid: String) -> void:
	var uids: Array[String] = [uid]
	delete_uids(uids)


func delete_selection() -> void:
	delete_uids(selection.duplicate())


func delete_uids(uids: Array[String]) -> void:
	var removed: Array[VaelmoraPropRecord] = []
	var hidden: Array[String] = []
	for uid in uids:
		var record := factory.record_for(_promote(uid))
		if record == null:
			continue
		if record.is_scene_prop():
			hidden.append(record.uid)
		else:
			removed.append(record)
	if removed.is_empty() and hidden.is_empty():
		return
	commands.run("Delete %d" % (removed.size() + hidden.size()), func(): _delete_do(removed, hidden), func(): _delete_undo(removed, hidden))
	notice.emit("Scene props are hidden rather than deleted so the level keeps owning them." if not hidden.is_empty() else "Deleted %d" % removed.size())


func _delete_do(removed: Array[VaelmoraPropRecord], hidden: Array[String]) -> void:
	for record in removed:
		factory.release(record.uid)
		layout.erase_record(record.uid)
	for uid in hidden:
		_set_visible(uid, false)


func _delete_undo(removed: Array[VaelmoraPropRecord], hidden: Array[String]) -> void:
	for record in removed:
		layout.add_record(record)
		factory.spawn(record)
	for uid in hidden:
		_set_visible(uid, true)


func duplicate_selection() -> void:
	var copies: Array[VaelmoraPropRecord] = []
	for uid in selection:
		var record := factory.record_for(uid)
		if record == null or record.is_scene_prop():
			continue
		var copy := record.duplicate_record()
		copy.uid = layout.next_uid()
		copy.transform = Transform3D(record.transform.basis, record.transform.origin + Vector3(snap_step if snap_enabled else 1.0, 0.0, 0.0))
		copy.note = "duplicate"
		copies.append(copy)
		layout.add_record(copy)
	if copies.is_empty():
		notice.emit("Only editor-placed props can be duplicated.")
		return
	commands.run("Duplicate %d" % copies.size(), func(): _spawn_records(copies), func(): _remove_records(copies))


func _spawn_records(records: Array[VaelmoraPropRecord]) -> void:
	for record in records:
		if not layout.index.has(record.uid):
			layout.add_record(record)
		factory.spawn(record)
		_refresh(record.uid)


func _remove_records(records: Array[VaelmoraPropRecord]) -> void:
	for record in records:
		factory.release(record.uid)
		layout.erase_record(record.uid)
	for uid in selection.duplicate():
		if not factory.nodes.has(uid):
			selection.erase(uid)
	selection_changed.emit(selection)


func select(uids: Array[String]) -> void:
	selection = uids.duplicate()
	for uid in selection:
		_refresh(uid)
	selection_changed.emit(selection)


func select_uid(uid: String) -> void:
	var uids: Array[String] = [uid]
	select(uids)


func clear_selection() -> void:
	selection.clear()
	preview.draw_selection([])
	selection_changed.emit(selection)


func toggle_visibility() -> void:
	if selection.is_empty():
		return
	var before := {}
	for uid in selection:
		var record := factory.record_for(uid)
		before[uid] = record.visible if record != null else true
	var after := {}
	for uid in before:
		after[uid] = not bool(before[uid])
	commands.run("Visibility", func(): _set_many(after), func(): _set_many(before))


func _set_many(values: Dictionary) -> void:
	for uid in values:
		_set_visible(uid, bool(values[uid]))


# Inspector door for a single prop: the same reversible write toggle_visibility does
# across the whole selection.
func set_visible_uid(uid: String, on: bool) -> void:
	var real := _promote(uid)
	var record := factory.record_for(real)
	var was := record.visible if record != null else true
	if bool(was) == bool(on):
		return
	commands.run("Visibility  %s" % _describe([real]), func(): _set_many({real: on}), func(): _set_many({real: was}))


func _set_visible(uid: String, on: bool) -> void:
	var record := factory.record_for(uid)
	if record != null:
		record.visible = on
	var node := factory.node_for(uid)
	if node != null and is_instance_valid(node):
		node.visible = on
		_refresh(uid)


func _refresh(uid: String) -> void:
	if not factory.navigation_ready:
		return
	var node := factory.node_for(uid)
	var record := factory.record_for(uid)
	if node == null or record == null or not is_instance_valid(node):
		return
	var obstacle := factory.obstacle_for(node)
	if obstacle:
		obstacle.enabled = _blocks_navigation(record.asset_path()) and record.visible


# A prop keeps its own yaw and its lift above the surface when it is dragged, so
# crossing sculpted ground seats it the way the original placement did.
func _reseat(from: Transform3D, origin: Vector3) -> Transform3D:
	var spin := atan2(-from.basis.z.x, -from.basis.z.z)
	var lift := from.origin.y - bridge.height_at(from.origin)
	var placed := bridge.aligned_transform(origin, spin, align_normals)
	return Transform3D(placed.basis * Basis.from_scale(from.basis.get_scale()), placed.origin + placed.basis.y * lift)


func _promote(uid: String) -> String:
	if factory.record_for(uid) != null:
		return uid
	var node := factory.node_for(uid)
	if node == null or not is_instance_valid(node):
		return uid
	var record := store.scene_record(layout, level, node)
	factory.deregister(uid)
	factory.adopt(record)
	for index in selection.size():
		if selection[index] == uid:
			selection[index] = record.uid
	preview.dirty = true
	return record.uid


func _snapshot(uids: Array[String]) -> Dictionary:
	var out := {}
	for uid in uids:
		var real := _promote(uid)
		var node := factory.node_for(real)
		if node != null and is_instance_valid(node):
			out[real] = node.global_transform
		else:
			var record := factory.record_for(real)
			if record != null:
				out[real] = record.transform
	return out


func _restore(values: Dictionary) -> void:
	for uid in values:
		_apply(uid, values[uid])


func _apply(uid: String, transform: Transform3D) -> void:
	factory.apply_transform(uid, transform)
	_refresh(uid)


func transform_selection(label: String, mutate: Callable, merge_key := "") -> void:
	if selection.is_empty():
		return
	var before := _snapshot(selection)
	if before.is_empty():
		return
	for uid in before:
		mutate.call(uid, before[uid])
	var after := _snapshot(selection)
	commands.run(label, func(): _restore(after), func(): _restore(before), merge_key)


func nudge(offset: Vector3, merge_key := "") -> void:
	transform_selection("Nudge", func(uid: String, from: Transform3D): _apply(uid, Transform3D(from.basis, from.origin + offset)), merge_key)


func rotate_selection(degrees: float, merge_key := "") -> void:
	transform_selection("Rotate", func(uid: String, from: Transform3D): _apply(uid, Transform3D(Basis(Vector3.UP, deg_to_rad(degrees)) * from.basis, from.origin)), merge_key)


func scale_selection(factor: float, merge_key := "") -> void:
	transform_selection("Scale", func(uid: String, from: Transform3D): _apply(uid, Transform3D(from.basis.scaled(Vector3.ONE * factor), from.origin)), merge_key)


func raise_selection(delta: float, merge_key := "") -> void:
	transform_selection("Elevation", func(uid: String, from: Transform3D): _apply(uid, Transform3D(from.basis, from.origin + Vector3.UP * delta)), merge_key)


# Absolute write for the inspector fields. The numbers shown are the prop's own, so a
# typed value has to land exactly where it says instead of being re-seated onto the
# surface the way a drag is.
func set_transform_absolute(uid: String, origin: Vector3, rotation_degrees: Vector3, scale: Vector3) -> void:
	var real := _promote(uid)
	var before := _snapshot([real])
	if before.is_empty():
		return
	var rotation := Vector3(deg_to_rad(rotation_degrees.x), deg_to_rad(rotation_degrees.y), deg_to_rad(rotation_degrees.z))
	var turned := Basis.from_euler(rotation).scaled(scale)
	_apply(real, Transform3D(turned, origin))
	var after := _snapshot([real])
	commands.run("Inspector  %s" % _describe([real]), func(): _restore(after), func(): _restore(before), "inspector:" + real)


func add_keepout_at_cursor(radius := KEEPOUT_RADIUS) -> void:
	var point: Vector3 = cursor.get("point", Vector3.INF)
	if not point.is_finite() or layout == null:
		notice.emit("Aim the camera at the ground before adding a protected volume.")
		return
	var zone := {"name": "Protected %d" % (layout.keepout.size() + 1), "position": point, "radius": radius}
	var index := layout.keepout.size()
	commands.run("Keep-out volume", func(): layout.keepout.insert(index, zone), func(): layout.keepout.remove_at(index))
	notice.emit("Protected volume, %.1f m around %.1f, %.1f" % [radius, point.x, point.z])


func _describe(uids: Array[String]) -> String:
	if uids.is_empty():
		return ""
	var record := factory.record_for(uids[0])
	var label := record.display_name() if record != null else _tail(String(uids[0]))
	return "%s +%d" % [label, uids.size() - 1] if uids.size() > 1 else label


# Layout uids double as level-relative node paths for authored props, so the label a
# developer reads is the last segment of whichever form the uid happens to be.
func _tail(uid: String) -> String:
	var parts := uid.split("/", false)
	return parts[parts.size() - 1] if not parts.is_empty() else uid


func undo() -> void:
	notice.emit(commands.undo())


func redo() -> void:
	notice.emit(commands.redo())


func save_layout() -> void:
	commands.break_merge()
	store.sync(factory, layout)
	layout.environment = tuner.snapshot()
	var error := store.save(layout)
	notice.emit("Layout saved  %s" % (error if not error.is_empty() else store.saved_to))


func load_layout_now() -> void:
	var loaded := store.load_layout()
	if loaded == null:
		notice.emit("No saved layout for this level yet.")
		return
	layout = loaded
	_merge_keepout()
	var report := store.apply(layout, factory, level)
	_register_authored_props()
	tuner.apply(layout.environment)
	commands.clear()
	clear_selection()
	notice.emit("Layout loaded  %d placed, %d overridden, %d unavailable" % [report.placed, report.adopted, report.missing])


func revert_scene_props() -> void:
	var count := store.revert(layout, factory, level)
	_register_authored_props()
	clear_selection()
	commands.clear()
	notice.emit("%d authored props handed back to the level scene" % count)


func readout() -> Dictionary:
	var point: Vector3 = cursor.get("point", Vector3.INF)
	return {
		"position": point,
		"height": float(cursor.get("height", 0.0)),
		"slope": float(cursor.get("slope", 0.0)),
		"region": cursor.get("region", Vector2i.ZERO),
		"texel": cursor.get("texel", Vector2i.ZERO),
		"target": cursor.get("uid", ""),
		"source": cursor.get("source", "miss"),
		"camera": rig.view_size,
		"placed": layout.placed_count() if layout != null else 0,
		"records": layout.props.size() if layout != null else 0,
		"tool": TOOL_NAMES[tool],
	}


func inspector_rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for uid in selection:
		var node := factory.node_for(uid)
		var record := factory.record_for(uid)
		if node == null and record == null:
			continue
		var transform := node.global_transform if node != null and is_instance_valid(node) else record.transform
		rows.append({
			"uid": uid,
			"label": record.display_name() if record != null else _tail(String(uid)),
			"kind": "authored override" if record != null and record.is_scene_prop() else "editor placed",
			"position": transform.origin,
			"rotation_degrees": transform.basis.orthonormalized().get_euler() * (180.0 / PI),
			"scale": transform.basis.get_scale(),
			"visible": record.visible if record != null else true,
			"category": record.category if record != null else _category_of(""),
			"slope_limit": _limit_of(record.scene_path) if record != null else 30.0,
			"spacing": _spacing_of(record.scene_path) if record != null else 3.0,
			"note": record.note if record != null else "",
		})
	return rows


func _exit_tree() -> void:
	if state != State.OFF and level != null and is_instance_valid(level):
		exit()




