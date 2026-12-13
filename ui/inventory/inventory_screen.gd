extends CanvasLayer

# Inventory screen, registered as the "Inventory" autoload. Press I to open or
# close (Esc also closes). The game pauses underneath; this layer keeps running.
#
# Layout: kit (character preview ringed by gear slots) | pack grid | details.
# Built in code like the rest of the project's UI, styled from the inventory
# colour bible in inventory_palette.gd.

const P := preload("res://ui/inventory/inventory_palette.gd")
const FIBRE_SHADER := preload("res://ui/inventory/fibre_panel.gdshader")
const CHARACTER := "res://characters/vaelmoran_female_168.glb"
const IDLE := &"wait"
const SLOT_PX := 60.0
const EQUIPPED_SLOT_PX := SLOT_PX * 1.25
const CARRY_LIMIT_KG := 20.0

var inventory := VaelmoraInventory.new()
var walker: Node

var _root: Control
var _slots: Array[VaelmoraInventorySlot] = []
var _current: VaelmoraInventorySlot
var _paused_by_us := false

# Header readouts
var _stamina_label: Label
var _lantern_label: Label
var _health_meter: _HeaderMeter
var _satiety_meter: _HeaderMeter
var _lantern_meter: _HeaderMeter
# Kit
var _stats_label: Label
var _preview_pivot: Node3D
var _preview_anim: AnimationPlayer
# Pack
var _load_bar: _LoadBar
var _load_label: Label
var _weight_bar: _LoadBar
var _weight_label: Label
var _pack_count_label: Label
var _pack_grid: GridContainer
# Details
var _detail_glyph: _BigGlyph
var _detail_name: Label
var _detail_meta: Label
var _detail_status: Label
var _detail_desc: Label
var _detail_numbers: Label
var _actions: VBoxContainer
var _feedback: Label
var _discard_armed := false
var _walker_hud_was := false
# Craft view
var _pack_title: Label
var _pack_view: Array[Control] = []
var _craft_view: ScrollContainer
var _craft_list: VBoxContainer
var _craft_toggle: Button
var _crafting := false


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	inventory.fill_starting_kit()
	_build()
	inventory.changed.connect(_refresh)
	_root.visible = false
	_select(_slots[0])
	_refresh()


func is_open() -> bool:
	return _root.visible


func open() -> void:
	if is_open():
		return
	# Construction Mode (F2) pauses the tree for its own UI; stay out of its way.
	if get_tree().paused:
		return
	walker = _find_walker()
	_set_walker_hud(false)
	get_tree().paused = true
	_paused_by_us = true
	_root.visible = true
	_root.modulate.a = 0.0
	create_tween().tween_property(_root, "modulate:a", 1.0, 0.16)
	_feedback.text = ""
	_refresh()
	if _current != null:
		_current.grab_focus()


func close() -> void:
	if not is_open():
		return
	_root.visible = false
	_disarm_discard()
	_set_walker_hud(true)
	if _paused_by_us:
		get_tree().paused = false
		_paused_by_us = false


func toggle() -> void:
	if is_open():
		close()
	else:
		open()


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.physical_keycode == KEY_I:
		toggle()
		get_viewport().set_input_as_handled()
	elif key.keycode == KEY_ESCAPE and is_open():
		close()
		get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	if is_open():
		_refresh_readouts()


# The walker draws its own status line; hide it so it doesn't bleed through.
func _set_walker_hud(on: bool) -> void:
	if walker != null and is_instance_valid(walker):
		var hud = walker.get("hud")
		if hud is CanvasItem:
			if not on:
				_walker_hud_was = hud.visible
				hud.visible = false
			else:
				hud.visible = _walker_hud_was


func _find_walker() -> Node:
	var scene := get_tree().current_scene
	return scene.find_child("Walker", true, false) if scene != null else null


# --------------------------------------------------------------------- build

func _build() -> void:
	_root = Control.new()
	_root.name = "Inventory Screen"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.theme = _make_theme()
	add_child(_root)

	var backdrop := ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(P.ABYSSAL_BLACK, 0.9)
	backdrop.material = _fibre(0.07, 0.55)
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(backdrop)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 36)
	for side in ["top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 26)
	_root.add_child(margin)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	margin.add_child(column)
	column.add_child(_build_header())
	column.add_child(_separator())

	var main := HBoxContainer.new()
	main.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main.add_theme_constant_override("separation", 14)
	column.add_child(main)
	main.add_child(_build_kit())
	main.add_child(_build_pack())
	main.add_child(_build_details())

	var hint := _label("Drag to move   ·   Double-click to use or equip   ·   Arrows + Enter   ·   I / Esc to close", 11, P.TEXT_FAINT)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(hint)


func _build_header() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	var title := _label("INVENTORY", 17, P.MYCELIUM_WHITE)
	title.add_theme_font_override("font", _spaced(4))
	row.add_child(title)
	var place := _label("Ash Basin", 12, P.TEXT_MUTED)
	place.size_flags_vertical = Control.SIZE_SHRINK_END
	row.add_child(place)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	_health_meter = _HeaderMeter.new()
	_health_meter.custom_minimum_size = Vector2(104, 28)
	_health_meter.caption = "♥ HEALTH"
	row.add_child(_health_meter)
	_satiety_meter = _HeaderMeter.new()
	_satiety_meter.custom_minimum_size = Vector2(104, 28)
	_satiety_meter.caption = "◉ SATIETY"
	row.add_child(_satiety_meter)
	_lantern_meter = _HeaderMeter.new()
	_lantern_meter.custom_minimum_size = Vector2(146, 28)
	_lantern_meter.caption = "◈ LANTERN"
	row.add_child(_lantern_meter)
	_stamina_label = _label("", 12, P.TEXT_MUTED)
	_lantern_label = _label("", 12, P.TEXT_MUTED)
	_stamina_label.visible = false
	_lantern_label.visible = false
	return row


func _build_kit() -> Control:
	var body := _panel("Kit", 0)
	var panel: Control = body[0]
	var box: VBoxContainer = body[1]
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_stretch_ratio = 1.0

	var figure_row := HBoxContainer.new()
	figure_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	figure_row.add_theme_constant_override("separation", 10)
	box.add_child(figure_row)

	var left := _slot_column(["head", "mask", "torso", "hands"])
	figure_row.add_child(left)
	figure_row.add_child(_build_preview())
	figure_row.add_child(_slot_column(["outer", "legs", "feet", "satchel"]))

	var belt := HBoxContainer.new()
	belt.alignment = BoxContainer.ALIGNMENT_CENTER
	belt.add_theme_constant_override("separation", 8)
	for key in ["lantern", "tool", "belt_a", "belt_b"]:
		belt.add_child(_labelled_slot({"area": "gear", "key": key}))
	box.add_child(belt)

	_stats_label = _label("", 12, P.TEXT_MUTED)
	_stats_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_stats_label)
	return panel


func _slot_column(keys: Array) -> Control:
	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 6)
	for key in keys:
		col.add_child(_labelled_slot({"area": "gear", "key": key}))
	return col


func _labelled_slot(ref: Dictionary) -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	var cap := _label(VaelmoraItems.SLOT_LABEL[ref.key].to_upper(), 9, P.TEXT_FAINT)
	cap.add_theme_font_override("font", _spaced(2))
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(cap)
	v.add_child(_make_slot(ref, EQUIPPED_SLOT_PX))
	return v


func _build_preview() -> Control:
	var container := SubViewportContainer.new()
	container.stretch = true
	container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	container.custom_minimum_size = Vector2(170, 300)
	container.mouse_filter = Control.MOUSE_FILTER_STOP
	container.mouse_default_cursor_shape = Control.CURSOR_DRAG
	container.gui_input.connect(_on_preview_input)

	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.transparent_bg = true
	vp.msaa_3d = Viewport.MSAA_4X
	container.add_child(vp)

	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = P.DEEP_BASALT.lerp(P.MYCELIUM_WHITE, 0.25)
	env.ambient_light_energy = 0.9
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	vp.add_child(world_env)

	var key := DirectionalLight3D.new()
	key.light_color = P.MYCELIUM_WHITE
	key.light_energy = 0.85
	key.rotation_degrees = Vector3(-28, -35, 0)
	vp.add_child(key)
	var rim := OmniLight3D.new()
	rim.light_color = P.BIO_TEAL
	rim.light_energy = 2.2
	rim.omni_range = 4.0
	rim.position = Vector3(-0.9, 1.6, -1.1)
	vp.add_child(rim)

	_preview_pivot = Node3D.new()
	vp.add_child(_preview_pivot)
	var scene := load(CHARACTER) as PackedScene
	var figure: Node3D = scene.instantiate() if scene != null else Node3D.new()
	# glTF faces +Z, which is toward the preview camera.
	_preview_pivot.add_child(figure)
	VaelmoraOutfit.follow(figure, inventory)
	_preview_anim = figure.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if _preview_anim != null and _preview_anim.has_animation(IDLE):
		_preview_anim.play(IDLE)
		_preview_anim.animation_finished.connect(func(_n): _preview_anim.play(IDLE))

	# Fit the camera to the figure, whatever scale the model was exported at.
	var bounds := _bounds_of(figure)
	var height := maxf(bounds.size.y, 0.5)
	var centre := bounds.get_center()
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = height * 0.2
	torus.outer_radius = height * 0.2 + height * 0.004
	var ring_mat := StandardMaterial3D.new()
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.albedo_color = Color(P.BIO_TEAL, 0.45)
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	torus.material = ring_mat
	ring.mesh = torus
	ring.position = Vector3(centre.x, bounds.position.y + 0.005, centre.z)
	vp.add_child(ring)

	var cam := Camera3D.new()
	cam.fov = 28.0
	var distance := height * 0.62 / tan(deg_to_rad(cam.fov * 0.5))
	cam.position = centre + Vector3(0, height * 0.08, distance)
	vp.add_child(cam)
	cam.look_at_from_position(cam.position, centre + Vector3(0, -height * 0.02, 0), Vector3.UP)
	return container


func _bounds_of(node: Node3D) -> AABB:
	var out := AABB()
	var first := true
	for child in node.find_children("*", "VisualInstance3D", true, false):
		var vis := child as VisualInstance3D
		var box := _global_xform(vis) * vis.get_aabb()
		out = box if first else out.merge(box)
		first = false
	return out


# Not in the tree yet when called, so accumulate transforms by hand.
func _global_xform(node: Node3D) -> Transform3D:
	var t := node.transform
	var p := node.get_parent()
	while p is Node3D:
		t = (p as Node3D).transform * t
		p = p.get_parent()
	return t


func _on_preview_input(event: InputEvent) -> void:
	var motion := event as InputEventMouseMotion
	if motion != null and motion.button_mask & MOUSE_BUTTON_MASK_LEFT:
		_preview_pivot.rotation.y += motion.relative.x * 0.012


func _build_pack() -> Control:
	# Fixed to the grid's width so the Craft view doesn't collapse the panel.
	var body := _panel("Pack", SLOT_PX * 6 + 6 * 5 + 34)
	var panel: Control = body[0]
	var box: VBoxContainer = body[1]

	var title_row := box.get_child(0) as HBoxContainer
	_pack_title = title_row.get_child(0) as Label
	_pack_count_label = _label("", 11, P.TEXT_MUTED)
	title_row.add_child(_pack_count_label)
	var sort := Button.new()
	sort.text = "Sort"
	sort.focus_mode = Control.FOCUS_NONE
	sort.pressed.connect(inventory.sort_pack)
	title_row.add_child(sort)
	_pack_view.append(sort)
	_craft_toggle = Button.new()
	_craft_toggle.text = "Craft"
	_craft_toggle.focus_mode = Control.FOCUS_NONE
	_craft_toggle.pressed.connect(_toggle_craft)
	title_row.add_child(_craft_toggle)
	title_row.add_theme_constant_override("separation", 6)

	_pack_grid = GridContainer.new()
	_pack_grid.columns = 6
	_pack_grid.add_theme_constant_override("h_separation", 6)
	_pack_grid.add_theme_constant_override("v_separation", 6)
	for i in VaelmoraInventory.PACK_SIZE:
		_pack_grid.add_child(_make_slot({"area": "pack", "key": i}))
	box.add_child(_pack_grid)
	_pack_view.append(_pack_grid)

	_craft_view = ScrollContainer.new()
	_craft_view.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_craft_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_craft_view.visible = false
	_craft_list = VBoxContainer.new()
	_craft_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_craft_list.add_theme_constant_override("separation", 10)
	_craft_view.add_child(_craft_list)
	box.add_child(_craft_view)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(spacer)
	_pack_view.append(spacer)

	var weight_row := HBoxContainer.new()
	weight_row.add_theme_constant_override("separation", 10)
	var weight_cap := _label("WEIGHT", 10, P.TEXT_MUTED)
	weight_cap.add_theme_font_override("font", _spaced(2))
	weight_row.add_child(weight_cap)
	_weight_bar = _LoadBar.new()
	_weight_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_weight_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_weight_bar.custom_minimum_size = Vector2(0, 6)
	weight_row.add_child(_weight_bar)
	_weight_label = _label("", 12, P.TEXT_MUTED)
	weight_row.add_child(_weight_label)
	box.add_child(weight_row)

	var load_row := HBoxContainer.new()
	load_row.add_theme_constant_override("separation", 10)
	var cap := _label("GUANO", 10, P.TEXT_MUTED)
	cap.add_theme_font_override("font", _spaced(2))
	load_row.add_child(cap)
	var guano_spacer := Control.new()
	guano_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	load_row.add_child(guano_spacer)
	_load_label = _label("", 12, P.TEXT_MUTED)
	load_row.add_child(_load_label)
	box.add_child(load_row)
	return panel


func _build_details() -> Control:
	var body := _panel("Details", 290)
	var panel: Control = body[0]
	var box: VBoxContainer = body[1]
	box.add_theme_constant_override("separation", 8)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	_detail_glyph = _BigGlyph.new()
	_detail_glyph.custom_minimum_size = Vector2(72, 72)
	head.add_child(_detail_glyph)
	var names := VBoxContainer.new()
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	names.alignment = BoxContainer.ALIGNMENT_CENTER
	_detail_name = _label("", 17, P.MYCELIUM_WHITE)
	_detail_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail_meta = _label("", 11, P.TEXT_MUTED)
	names.add_child(_detail_name)
	names.add_child(_detail_meta)
	head.add_child(names)
	box.add_child(head)

	_detail_status = _label("", 12, P.AMBER)
	_detail_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_detail_status)
	box.add_child(_separator())
	_detail_desc = _label("", 13, Color(P.MYCELIUM_WHITE, 0.8))
	_detail_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_detail_desc)
	_detail_numbers = _label("", 12, P.TEXT_MUTED)
	box.add_child(_detail_numbers)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(spacer)
	_feedback = _label("", 12, P.BIO_TEAL)
	_feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_feedback)
	_actions = VBoxContainer.new()
	_actions.add_theme_constant_override("separation", 6)
	box.add_child(_actions)
	return panel


func _make_slot(ref: Dictionary, size_px := SLOT_PX) -> VaelmoraInventorySlot:
	var slot := VaelmoraInventorySlot.new()
	slot.setup(inventory, ref, size_px)
	slot.picked.connect(_select)
	slot.activated.connect(_primary_action)
	slot.dropped.connect(_on_dropped)
	_slots.append(slot)
	return slot


# ------------------------------------------------------------------ helpers

func _panel(title: String, width: float) -> Array:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = P.PANEL_FILL
	style.border_color = P.CAVERN_SLATE
	style.set_border_width_all(1)
	style.set_corner_radius_all(2)
	style.set_content_margin_all(16)
	panel.add_theme_stylebox_override("panel", style)
	panel.material = _fibre(0.06, 0.0)
	if width > 0:
		panel.custom_minimum_size.x = width
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)
	var title_row := HBoxContainer.new()
	var t := _label(title.to_upper(), 11, P.TEXT_MUTED)
	t.add_theme_font_override("font", _spaced(3))
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_row.add_child(t)
	box.add_child(title_row)
	return [panel, box]


func _fibre(strength: float, vignette: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = FIBRE_SHADER
	m.set_shader_parameter("strength", strength)
	m.set_shader_parameter("vignette", vignette)
	return m


func _separator() -> Control:
	var line := ColorRect.new()
	line.color = Color(P.CAVERN_SLATE, 0.8)
	line.custom_minimum_size = Vector2(0, 1)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return line


func _label(text: String, size_px: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_color", color)
	return l


func _spaced(px: int) -> FontVariation:
	var f := FontVariation.new()
	f.base_font = ThemeDB.fallback_font
	f.spacing_glyph = px
	return f


func _make_theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = 14
	t.set_color("font_color", "Label", P.MYCELIUM_WHITE)
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(P.ABYSSAL_BLACK, 0.4)
	normal.border_color = P.CAVERN_SLATE
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(2)
	normal.content_margin_left = 12
	normal.content_margin_right = 12
	normal.content_margin_top = 6
	normal.content_margin_bottom = 6
	var hover := normal.duplicate() as StyleBoxFlat
	hover.border_color = Color(P.BIO_TEAL, 0.6)
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Color(P.BIO_TEAL, 0.14)
	pressed.border_color = P.BIO_TEAL
	var disabled := normal.duplicate() as StyleBoxFlat
	disabled.border_color = Color(P.CAVERN_SLATE, 0.45)
	var focus := StyleBoxFlat.new()
	focus.draw_center = false
	focus.border_color = P.BIO_TEAL
	focus.set_border_width_all(1)
	focus.set_corner_radius_all(2)
	t.set_stylebox("normal", "Button", normal)
	t.set_stylebox("hover", "Button", hover)
	t.set_stylebox("pressed", "Button", pressed)
	t.set_stylebox("disabled", "Button", disabled)
	t.set_stylebox("focus", "Button", focus)
	t.set_color("font_color", "Button", P.MYCELIUM_WHITE)
	t.set_color("font_hover_color", "Button", P.MYCELIUM_WHITE)
	t.set_color("font_pressed_color", "Button", P.BIO_TEAL)
	t.set_color("font_disabled_color", "Button", P.TEXT_FAINT)
	t.set_font_size("font_size", "Button", 13)
	return t


# ---------------------------------------------------------------- behaviour

func _select(slot: VaelmoraInventorySlot) -> void:
	if _current == slot:
		return
	if _current != null:
		_current.selected = false
		_current.queue_redraw()
	_current = slot
	_current.selected = true
	_current.queue_redraw()
	_disarm_discard()
	_feedback.text = ""
	_refresh_details()


func _on_dropped(from: Dictionary, to: Dictionary) -> void:
	if inventory.move(from, to):
		for s in _slots:
			if s.ref == to:
				s.grab_focus()
				_select(s)


func _refresh() -> void:
	for s in _slots:
		s.queue_redraw()
	_refresh_details()
	_refresh_readouts()
	_stats_label.text = _worn_summary()
	var w := inventory.guano_kg()
	var cap := inventory.guano_capacity()
	var total_weight := inventory.weight()
	_weight_bar.fraction = total_weight / CARRY_LIMIT_KG
	_weight_bar.queue_redraw()
	_weight_label.text = "%.1f / %.0f kg" % [total_weight, CARRY_LIMIT_KG]
	_weight_label.add_theme_color_override("font_color",
		P.MUTED_CRIMSON if total_weight > CARRY_LIMIT_KG else (P.AMBER if total_weight > CARRY_LIMIT_KG * 0.85 else P.TEXT_MUTED))
	var bag := "by hand" if inventory.gear["satchel"] == null else "in bag"
	_load_label.text = "%.1f / %.0f kg %s" % [w, cap, bag]
	_load_label.add_theme_color_override("font_color",
		P.MUTED_CRIMSON if w > cap else (P.AMBER if w > cap * 0.85 else P.TEXT_MUTED))
	var used := 0
	var last_used := -1
	for i in inventory.pack.size():
		if inventory.pack[i] != null:
			used += 1
			last_used = i
	_pack_count_label.text = "%d / %d slots" % [used, VaelmoraInventory.PACK_SIZE]
	var visible_slots := mini(VaelmoraInventory.PACK_SIZE, maxi(_pack_grid.columns, ((last_used / _pack_grid.columns) + 2) * _pack_grid.columns))
	for i in VaelmoraInventory.PACK_SIZE:
		_pack_grid.get_child(i).visible = i < visible_slots
	if _crafting:
		_refresh_craft()


func _survival() -> Node:
	var s := get_node_or_null(^"/root/Survival")
	return s if s != null and s.active else null


func _refresh_readouts() -> void:
	var sv := _survival()
	if sv != null:
		_health_meter.value = sv.health / sv.max_health
		_health_meter.readout = "%d%%" % roundi(_health_meter.value * 100.0)
		_health_meter.tint = P.MUTED_CRIMSON if _health_meter.value < 0.3 else P.BIO_TEAL
		_satiety_meter.value = sv.satiety / 100.0
		_satiety_meter.readout = "%d%%" % roundi(sv.satiety)
		_satiety_meter.tint = P.MUTED_CRIMSON if sv.satiety < 12.0 else (P.AMBER if sv.satiety < 25.0 else P.BIO_TEAL)
		_lantern_meter.value = sv.fuel_fraction()
		_lantern_meter.readout = "%d ml · %s" % [roundi(sv.tank_ml), sv.LANTERN_NAME[sv.lantern]]
		_lantern_meter.tint = P.MUTED_CRIMSON if _lantern_meter.value < 0.12 else (P.AMBER if _lantern_meter.value < 0.25 else P.BIO_TEAL)
		_satiety_meter.visible = true
	elif walker != null and is_instance_valid(walker):
		_health_meter.caption = "♥ STAMINA"
		_health_meter.value = float(walker.get("stamina")) / 100.0
		_health_meter.readout = "%d%%" % roundi(_health_meter.value * 100.0)
		_health_meter.tint = P.AMBER if _health_meter.value < 0.25 else P.BIO_TEAL
		_satiety_meter.visible = false
		if walker.get("has_lantern"):
			var fuel: float = walker.get("fuel")
			_lantern_meter.value = fuel
			_lantern_meter.readout = "%d%% oil" % roundi(fuel * 100.0)
			_lantern_meter.tint = P.MUTED_CRIMSON if fuel < 0.12 else (P.AMBER if fuel < 0.25 else P.BIO_TEAL)
		else:
			_lantern_meter.readout = "—"
		_satiety_meter.readout = "—"
	else:
		_health_meter.readout = "—"
		_satiety_meter.readout = "—"
		_lantern_meter.readout = "—"
	for meter in [_health_meter, _satiety_meter, _lantern_meter]:
		meter.queue_redraw()


func _refresh_details() -> void:
	for c in _actions.get_children():
		c.queue_free()
	var s: Variant = _current.stack() if _current != null else null
	_detail_glyph.kind = ""
	_detail_glyph.texture = null
	_detail_glyph.tint = P.MYCELIUM_WHITE
	if s == null:
		_detail_name.text = "Empty"
		if _current != null and _current.ref.area == "gear":
			_detail_meta.text = "%s slot" % VaelmoraItems.SLOT_LABEL[_current.ref.key]
			_detail_glyph.kind = VaelmoraItems.SLOT_GLYPH[_current.ref.key]
			_detail_glyph.tint = P.TEXT_FAINT
		else:
			_detail_meta.text = "Pack"
		_detail_status.text = ""
		_detail_desc.text = "Drag an item here, or select one to see what it is for."
		_detail_numbers.text = ""
		_detail_glyph.queue_redraw()
		return

	var d := VaelmoraItems.def(s.id)
	var where := "Pack"
	if _current.ref.area == "gear":
		var taken: Array = VaelmoraItems.occupies(s.id).map(func(k): return VaelmoraItems.SLOT_LABEL[k])
		where = "Worn · %s" % (" + ".join(PackedStringArray(taken)) if not taken.is_empty() else VaelmoraItems.SLOT_LABEL[_current.ref.key])
	if _current.ref.key is String and str(_current.ref.key).begins_with("belt"):
		where = "On belt"
	_detail_glyph.kind = d.icon
	_detail_glyph.texture = d.get("thumbnail")
	_detail_glyph.tint = P.MYCELIUM_WHITE.lerp(P.MUTED_CRIMSON, 0.55) if s.taint > 0.0 else P.MYCELIUM_WHITE
	_detail_glyph.queue_redraw()
	_detail_name.text = d.name if s.count <= 1 else "%s  ×%d" % [d.name, s.count]
	_detail_meta.text = "%s   ·   %s" % [VaelmoraItems.CATEGORY_LABEL[d.category], where]

	# Status: crimson outranks amber, and each only appears when it is true.
	var status := ""
	var status_color := P.AMBER
	if s.taint > 0.0:
		status = "Contaminated  %d%%  —  ash in the flesh" % roundi(s.taint * 100.0)
		status_color = P.MUTED_CRIMSON
	elif d.category in ["gear", "tool"] and s.wear < 0.4:
		status = "Worn  %d%%  —  %s" % [roundi(s.wear * 100.0), "clogging, replace soon" if d.icon == "mask" else "needs mending"]
	elif inventory.is_low(s.id):
		status = "Low supply  —  %d carried" % inventory.total_of(s.id)
	_detail_status.text = status
	_detail_status.add_theme_color_override("font_color", status_color)
	_detail_status.visible = status != ""
	_detail_desc.text = d.desc

	var lines := PackedStringArray()
	var stats: Dictionary = d.get("stats", {})
	var equip_preview: bool = d.get("slot", "") != "" and d.get("slot", "") != "belt"
	var before: Dictionary = inventory.worn_stats()
	var after: Dictionary = before.duplicate()
	if equip_preview:
		var replacing := {}
		for key in VaelmoraItems.occupies(s.id):
			var owner := inventory.worn_in(key)
			if owner != "":
				replacing[owner] = inventory.gear[owner]
		for old in replacing.values():
			for stat in VaelmoraItems.def(old.id).get("stats", {}):
				after[stat] = after.get(stat, 0) - VaelmoraItems.def(old.id).stats[stat]
	for k in stats:
		if k in VaelmoraItems.LIVE_STATS:
			if equip_preview:
				after[k] = after.get(k, 0) + stats[k]
				lines.append("%s  %d → %d" % [k, before.get(k, 0), after.get(k, 0)])
			else:
				lines.append("%s  +%d" % [k, stats[k]])
		elif VaelmoraItems.STAT_NOTE.has(k):
			lines.append("%s  +%d  ·  %s" % [k, stats[k], VaelmoraItems.STAT_NOTE[k]])
	if d.has("carry"):
		lines.append("Carry  +%.0f kg" % d.carry)
	if d.category in ["gear", "tool"]:
		lines.append("Condition  %d%%" % roundi(s.wear * 100.0))
	lines.append("Weight  %.2f kg%s" % [d.weight * s.count, "" if s.count <= 1 else "  (%.2f each)" % d.weight])
	_detail_numbers.text = "\n".join(lines)

	_add_actions(s, d)


# What worn gear does, in its own terms: "Warmth 5 (hunger +19% outside)".
func _worn_summary() -> String:
	var stats := inventory.worn_stats()
	var sv := get_node_or_null(^"/root/Survival")
	var parts := PackedStringArray()
	for k in VaelmoraItems.LIVE_STATS:
		var effect := ""
		if sv != null:
			match k:
				"Warmth":
					var extra: float = sv.COLD_HUNGER * clampf(1.0 - sv.gear_stat("Warmth") / sv.WARMTH_FULL, 0.0, 1.0)
					effect = "hunger +%d%% outside" % roundi(extra * 100.0) if extra > 0.005 else "warm enough"
				"Filtration":
					effect = "spores -%d%%" % roundi(sv.filtration() * 100.0)
				"Protection":
					effect = "stings -%d%%" % roundi(minf(sv.gear_stat("Protection") * sv.PROTECTION_PER_POINT, sv.MAX_SWARM_WARD))
				"Swarm ward":
					effect = "stings -%d%% in all" % roundi(sv.swarm_ward() * 100.0)
		if stats[k] == 0 and k != "Warmth":
			continue
		parts.append("%s %d%s" % [k, stats[k], " (%s)" % effect if effect != "" else ""])
	return "   ·   ".join(parts)


func _add_actions(s: Dictionary, d: Dictionary) -> void:
	var ref := inventory.resolve(_current.ref)
	var in_gear: bool = ref.area == "gear"
	var pack_full := inventory.first_empty_pack() < 0
	if d.has("use"):
		_action(_use_label(d.use), _use.bind(ref))
	if d.get("slot", "") != "":
		if in_gear:
			_action("Stow in pack" if d.slot == "belt" else "Unequip", _unequip.bind(ref.key), pack_full)
		else:
			_action("Move to belt" if d.slot == "belt" else "Equip", _equip.bind(ref))
	if s.count > 1:
		_action("Split stack", _split.bind(ref), pack_full)
	var discard := _action("Discard — press again" if _discard_armed else "Discard", _discard.bind(ref))
	discard.add_theme_color_override("font_color", P.MUTED_CRIMSON if _discard_armed else Color(P.MUTED_CRIMSON, 0.8))
	discard.add_theme_color_override("font_hover_color", P.MUTED_CRIMSON)


func _action(text: String, call: Callable, disabled := false) -> Button:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.disabled = disabled
	b.pressed.connect(call)
	_actions.add_child(b)
	return b


func _use_label(effect: String) -> String:
	match effect:
		"refuel": return "Refill lantern"
		"drink": return "Drink"
		"eat", "eat_tainted": return "Eat"
		"salve": return "Apply"
	return "Use"


func _primary_action(slot: VaelmoraInventorySlot) -> void:
	_select(slot)
	var s: Variant = slot.stack()
	if s == null:
		return
	var d := VaelmoraItems.def(s.id)
	var ref := inventory.resolve(slot.ref)
	if d.has("use"):
		_use(ref)
	elif ref.area == "gear":
		_unequip(ref.key)
	elif d.get("slot", "") != "":
		_equip(ref)


func _use(ref: Dictionary) -> void:
	var s: Variant = inventory.get_at(ref)
	if s == null:
		return
	var effect: String = VaelmoraItems.def(s.id).use
	var has_walker := walker != null and is_instance_valid(walker)
	var msg := ""
	var colour := P.BIO_TEAL
	var sv := _survival()
	if sv != null:
		_use_survival(ref, s, sv)
		return
	match effect:
		"refuel":
			if not has_walker or not walker.get("has_lantern"):
				_say("No lantern is lit to take the oil.", P.TEXT_MUTED)
				return
			if walker.get("fuel") > 0.97:
				_say("The lantern is already full.", P.TEXT_MUTED)
				return
			walker.set("fuel", 1.0)
			msg = "Lantern refilled. The globe brightens."
		"drink":
			_restore_stamina(40.0)
			msg = "Cool seep water. Your breath steadies."
		"eat":
			_restore_stamina(20.0)
			msg = "Chewy and faintly sweet."
		"eat_tainted":
			_restore_stamina(20.0)
			msg = "It fills you, but ash catches in your throat."
			colour = P.MUTED_CRIMSON
		"salve":
			msg = "The sting under the filter eases."
	inventory.take_one(ref)
	_say(msg, colour)


# Item effects while the survival loop runs: fuel goes to the lantern's tank,
# food to satiety and health.
func _use_survival(ref: Dictionary, s: Dictionary, sv: Node) -> void:
	var d := VaelmoraItems.def(s.id)
	match d.use:
		"refuel":
			var room: float = sv.TANK_ML - sv.tank_ml
			if room < 1.0:
				_say("The lantern is already full.", P.TEXT_MUTED)
				return
			var poured: float = sv.add_fuel(d.get("fuel_ml", sv.FLASK_ML))
			var spilled: float = d.get("fuel_ml", sv.FLASK_ML) - poured
			inventory.take_one(ref)
			_say("Poured %d ml into the lantern.%s" % [roundi(poured), "  %d ml spilled." % roundi(spilled) if spilled >= 1.0 else ""], P.BIO_TEAL)
		"eat", "eat_tainted":
			var sat: float = d.get("satiety", 8.0)
			var heal: float = d.get("heal_pct", 0.0)
			sv.feed(sat)
			if heal > 0.0:
				sv.heal_pct(heal)
			_restore_stamina(10.0)
			inventory.take_one(ref)
			var gains := "+%d satiety" % roundi(sat) + ("  ·  +%d%% health" % roundi(heal) if heal > 0.0 else "")
			if d.use == "eat_tainted":
				_say("It fills you, but ash catches in your throat.  " + gains, P.MUTED_CRIMSON)
			else:
				_say("Eaten.  " + gains, P.BIO_TEAL)
		"drink":
			_restore_stamina(40.0)
			inventory.take_one(ref)
			_say("Cool seep water. Your breath steadies.", P.BIO_TEAL)
		"bait":
			_say("Throw it from the belt with B, out in the field.", P.TEXT_MUTED)
		_:
			inventory.take_one(ref)
			_say("Used.", P.TEXT_MUTED)


func _restore_stamina(amount: float) -> void:
	if walker != null and is_instance_valid(walker) and walker.get("stamina") != null:
		walker.set("stamina", minf(100.0, walker.get("stamina") + amount))


func _equip(ref: Dictionary) -> void:
	var s: Variant = inventory.get_at(ref)
	if s == null:
		return
	var d := VaelmoraItems.def(s.id)
	if inventory.equip(ref):
		_say("%s %s." % [d.name, "moved to belt" if d.slot == "belt" else "equipped"], P.BIO_TEAL)


func _unequip(slot: String) -> void:
	slot = inventory.resolve({"area": "gear", "key": slot}).key
	var s: Variant = inventory.gear[slot]
	if s != null and inventory.unequip(slot):
		_say("%s stowed in pack." % VaelmoraItems.def(s.id).name, P.TEXT_MUTED)


func _split(ref: Dictionary) -> void:
	if inventory.split(ref):
		_say("Stack split.", P.TEXT_MUTED)


func _discard(ref: Dictionary) -> void:
	if not _discard_armed:
		_discard_armed = true
		_refresh_details()
		_feedback.text = "Press Discard again to destroy this item."
		_feedback.add_theme_color_override("font_color", P.MUTED_CRIMSON)
		return
	var s: Variant = inventory.get_at(ref)
	_discard_armed = false
	if s != null:
		var item_name: String = VaelmoraItems.def(s.id).name
		inventory.discard(ref)
		_say("%s left behind." % item_name, P.TEXT_MUTED)


func _disarm_discard() -> void:
	if _discard_armed:
		_discard_armed = false
		_refresh_details()


func _say(text: String, colour: Color) -> void:
	_feedback.text = text
	_feedback.add_theme_color_override("font_color", colour)


# ------------------------------------------------------------------- craft

func _toggle_craft() -> void:
	_crafting = not _crafting
	_craft_toggle.text = "Pack" if _crafting else "Craft"
	_pack_title.text = "CRAFT" if _crafting else "PACK"
	for c in _pack_view:
		c.visible = not _crafting
	_pack_count_label.visible = not _crafting
	_craft_view.visible = _crafting
	if _crafting:
		_refresh_craft()


func _refresh_craft() -> void:
	for c in _craft_list.get_children():
		c.queue_free()
	var sv := _survival()
	var at_home: bool = sv != null and sv.at_dwelling
	var where := _label("At the dwelling: recipes can be made here." if at_home else "Crafting needs the dwelling. Return home to make these.", 12, P.BIO_TEAL if at_home else P.AMBER)
	where.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_craft_list.add_child(where)
	for recipe in VaelmoraRecipes.LIST:
		_craft_list.add_child(_recipe_row(recipe, at_home))


func _recipe_row(recipe: Dictionary, at_home: bool) -> Control:
	var d := VaelmoraItems.def(recipe.id)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var glyph := _BigGlyph.new()
	glyph.kind = d.icon
	glyph.custom_minimum_size = Vector2(44, 44)
	glyph.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(glyph)
	var text := VBoxContainer.new()
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.add_theme_constant_override("separation", 1)
	text.add_child(_label(d.name, 14, P.MYCELIUM_WHITE))
	var why := _label(recipe.why, 11, P.TEXT_MUTED)
	why.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.add_child(why)
	var needs := HFlowContainer.new()
	needs.add_theme_constant_override("h_separation", 12)
	for id in recipe.needs:
		var have := inventory.total_of(id)
		var want: int = recipe.needs[id]
		needs.add_child(_label("%s  %d/%d" % [VaelmoraItems.def(id).name, mini(have, want), want], 11,
			Color(P.MYCELIUM_WHITE, 0.75) if have >= want else P.AMBER))
	text.add_child(needs)
	row.add_child(text)
	var make := Button.new()
	make.text = "Craft"
	make.focus_mode = Control.FOCUS_NONE
	make.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	make.disabled = not at_home or not VaelmoraRecipes.can_craft(inventory, recipe)
	make.pressed.connect(_craft.bind(recipe))
	row.add_child(make)
	return row


func _craft(recipe: Dictionary) -> void:
	if VaelmoraRecipes.craft(inventory, recipe):
		var name_text: String = VaelmoraItems.def(recipe.id).name
		_say("Crafted %s. It's in the pack: equip it from there." % name_text, P.BIO_TEAL)


# --------------------------------------------------------------- small views

class _LoadBar extends Control:
	var fraction := 0.0
	func _draw() -> void:
		var Pal := VaelmoraInventoryPalette
		draw_rect(Rect2(Vector2.ZERO, size), Color(Pal.CAVERN_SLATE, 0.6))
		var c := Color(Pal.MYCELIUM_WHITE, 0.55)
		if fraction > 1.0:
			c = Pal.MUTED_CRIMSON
		elif fraction > 0.85:
			c = Pal.AMBER
		draw_rect(Rect2(Vector2.ZERO, Vector2(size.x * clampf(fraction, 0.0, 1.0), size.y)), c)


class _HeaderMeter extends Control:
	var caption := ""
	var readout := "—"
	var value := 0.0
	var tint := VaelmoraInventoryPalette.BIO_TEAL
	func _draw() -> void:
		var Pal := VaelmoraInventoryPalette
		var font := get_theme_default_font()
		draw_string(font, Vector2(0, 10), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Pal.TEXT_MUTED)
		draw_string(font, Vector2(size.x, 10), readout, HORIZONTAL_ALIGNMENT_RIGHT, -1, 10, Pal.MYCELIUM_WHITE)
		var track := Rect2(0, 17, size.x, 4)
		draw_rect(track, Color(Pal.CAVERN_SLATE, 0.65))
		draw_rect(Rect2(track.position, Vector2(track.size.x * clampf(value, 0.0, 1.0), track.size.y)), tint)


class _BigGlyph extends Control:
	var kind := ""
	var tint := Color.WHITE
	var texture: Texture2D
	func _draw() -> void:
		var Pal := VaelmoraInventoryPalette
		var r := Rect2(Vector2.ZERO, size)
		draw_rect(r, Pal.SLOT_FILL)
		draw_rect(r.grow(-0.5), Pal.CAVERN_SLATE, false, 1.0)
		if texture != null:
			draw_texture_rect(texture, r.grow(-size.x * 0.12), false, tint)
		elif kind != "":
			VaelmoraItemGlyphs.draw(self, kind, r.grow(-size.x * 0.18), tint, 1.6)
