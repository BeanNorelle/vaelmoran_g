extends CanvasLayer
class_name VaelmoraEditorUI

# Construction Mode's interface, built in code the way the walker builds its own HUD.
# Panels sit above the world but never take focus from it, and every control maps onto
# a ConstructionMode call, so the mode stays the only place editor state is kept.
const THUMB := 92
const VIEWS := ["Isometric", "Top down", "Front", "Free"]
const DEBUG_VIEWS := ["Nothing", "Overdraw", "Wireframe"]
const LEGEND := """F2 construction on / off        F5 playtest from the cursor
1 Select   2 Place   3 Scatter   4 Erase
W A S D pan (shift faster)   Q E orbit   wheel zoom   middle-drag orbit
T top down   N front   Y ortho / perspective
left click pick or place    shift+click add to selection
alt+drag rotate   ctrl+drag scale   plain drag move
arrows nudge    , . yaw    [ ] raise    - = scale    H hide
Inspector rotation edits pitch / yaw / roll    Delete remove    Ctrl+D duplicate    Ctrl+Z undo   Ctrl+Shift+Z redo
Ctrl+S save layout   Ctrl+O load   Ctrl+G grid snap on / off
/ this legend    right click cancel"""

var mode: VaelmoraConstructionMode
var library: VaelmoraAssetLibrary
var thumbnails: VaelmoraAssetThumbnails

var root: Control
var toolbar: PanelContainer
var browser: PanelContainer
var inspector: PanelContainer
var status: PanelContainer
var legend: PanelContainer
var search: LineEdit
var filter: OptionButton
var assets: ItemList
var asset_count: Label
var asset_rows: Array = []
var tool_buttons: Array[Button] = []
var readout: Label
var detail: Label
var message: Label
var inspector_body: VBoxContainer
var environment_body: VBoxContainer
var scatter_body: VBoxContainer
var scatter_detail: Label
var selected_index := -1
var primed := false


func _ready() -> void:
	layer = 6
	set_process(false)


func build(owner: VaelmoraConstructionMode, catalogue: VaelmoraAssetLibrary, renderer: VaelmoraAssetThumbnails) -> void:
	mode = owner
	library = catalogue
	thumbnails = renderer
	root = Control.new()
	root.name = "Root"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	root.theme = _build_theme()
	_build_toolbar()
	_build_browser()
	_build_inspector()
	_build_status()
	_build_legend()
	mode.notice.connect(_on_notice)
	mode.selection_changed.connect(_on_selection)
	mode.state_changed.connect(_on_state)
	mode.cursor_updated.connect(_on_cursor)
	visible = false


func prime(catalogue: VaelmoraAssetLibrary, renderer: VaelmoraAssetThumbnails) -> void:
	library = catalogue
	thumbnails = renderer
	if not primed:
		primed = true
		thumbnails.thumbnail_ready.connect(_on_thumbnail)
	_build_filter()
	fill_assets()


func show_panel(on: bool) -> void:
	visible = on
	if on:
		refresh_tools()
		fill_assets()
		rebuild_inspector()


func toggle_legend() -> void:
	legend.visible = not legend.visible


# The root layer ignores input so the world keeps its focus, which leaves the
# viewport with no hovered control to report; the docks are measured directly.
func pointer_over_panel(point: Vector2) -> bool:
	for panel in [toolbar, browser, inspector, status, legend]:
		if panel and is_instance_valid(panel) and panel.visible and Rect2(panel.get_global_position(), panel.size).has_point(point):
			return true
	return false


func _build_theme() -> Theme:
	var theme := Theme.new()
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color(VaelmoraColorBible.SURFACE, 0.92)
	panel.border_color = VaelmoraColorBible.BORDER
	panel.set_border_width_all(1)
	panel.set_content_margin_all(7)
	theme.set_stylebox("panel", "PanelContainer", panel)
	var field := StyleBoxFlat.new()
	field.bg_color = VaelmoraColorBible.BASALT
	field.border_color = VaelmoraColorBible.BORDER
	field.set_border_width_all(1)
	field.set_content_margin_all(4)
	for kind in ["Button", "LineEdit", "OptionButton", "SpinBox", "ColorPickerButton", "ItemList"]:
		theme.set_stylebox("normal", kind, field)
		theme.set_stylebox("focus", kind, field)
		theme.set_stylebox("read_only", kind, field)
	var hovered := field.duplicate()
	hovered.bg_color = VaelmoraColorBible.AMBIENT
	theme.set_stylebox("hover", "Button", hovered)
	var active := field.duplicate()
	active.bg_color = VaelmoraColorBible.ACCENT
	for state in ["pressed", "selected", "selected_hover"]:
		theme.set_stylebox(state, "Button", active)
	for token in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		theme.set_color(token, "Button", VaelmoraColorBible.TEXT_PRIMARY)
	theme.set_color("font_selected_color", "Button", VaelmoraColorBible.ABYSS)
	theme.set_color("font_color", "Label", VaelmoraColorBible.TEXT_PRIMARY)
	theme.set_color("font_color", "LineEdit", VaelmoraColorBible.TEXT_PRIMARY)
	theme.set_color("font_placeholder_color", "LineEdit", VaelmoraColorBible.TEXT_MUTED)
	theme.set_color("font_color", "ItemList", VaelmoraColorBible.TEXT_PRIMARY)
	return theme


func _dock(node: Control, anchors: Vector4, rect: Vector4) -> void:
	node.anchor_left = anchors.x
	node.anchor_top = anchors.y
	node.anchor_right = anchors.z
	node.anchor_bottom = anchors.w
	node.offset_left = rect.x
	node.offset_top = rect.y
	node.offset_right = rect.z
	node.offset_bottom = rect.w


func _column(parent: Node, horizontal := false) -> BoxContainer:
	var box: BoxContainer = HBoxContainer.new() if horizontal else VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	parent.add_child(box)
	return box


func _label(text: String, size := 12, muted := false) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size)
	if muted:
		label.add_theme_color_override("font_color", VaelmoraColorBible.TEXT_MUTED)
	return label


func _heading(text: String) -> Label:
	var label := _label(text, 12)
	label.add_theme_color_override("font_color", VaelmoraColorBible.ACCENT)
	return label


func _divider(horizontal := true) -> Control:
	var line: Control = HSeparator.new() if horizontal else VSeparator.new()
	if not horizontal:
		line.custom_minimum_size = Vector2(8, 20)
	return line


func _action(text: String, handler: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(handler)
	return button


func _check(text: String, option: String) -> CheckBox:
	var box := CheckBox.new()
	box.text = text
	box.button_pressed = bool(mode.get_option(option))
	box.focus_mode = Control.FOCUS_NONE
	box.toggled.connect(func(on): mode.set_option(option, on))
	return box


func _spin(parent: Node, text: String, minimum: float, maximum: float, step: float, value: float) -> SpinBox:
	var field := SpinBox.new()
	field.min_value = minimum
	field.max_value = maximum
	field.step = step
	field.value = clampf(value, minimum, maximum)
	field.update_on_text_changed = 1
	field.tooltip_text = text
	field.custom_minimum_size = Vector2(96, 0)
	parent.add_child(field)
	return field


func _choice(parent: Node, options: Array, index: int) -> OptionButton:
	var picker := OptionButton.new()
	for option in options:
		picker.add_item(String(option))
	picker.select(clampi(index, 0, maxi(0, options.size() - 1)))
	picker.focus_mode = Control.FOCUS_NONE
	parent.add_child(picker)
	return picker


func _build_toolbar() -> void:
	toolbar = PanelContainer.new()
	toolbar.name = "Toolbar"
	root.add_child(toolbar)
	_dock(toolbar, Vector4(0, 0, 1, 0), Vector4(6, 6, -6, 78))
	var stack := _column(toolbar)
	var line := _column(stack, true)
	line.add_child(_heading("CONSTRUCTION MODE"))
	line.add_child(_divider(false))
	for index in VaelmoraConstructionMode.TOOL_NAMES.size():
		var name := String(VaelmoraConstructionMode.TOOL_NAMES[index])
		var button := Button.new()
		button.toggle_mode = true
		button.text = "%d  %s" % [index + 1, name]
		button.focus_mode = Control.FOCUS_NONE
		button.tooltip_text = "Switch to the %s tool (key %d)" % [name.to_lower(), index + 1]
		button.toggled.connect(_tool_pressed.bind(index))
		line.add_child(button)
		tool_buttons.append(button)
	line.add_child(_divider(false))
	line.add_child(_action("Undo", mode.undo))
	line.add_child(_action("Redo", mode.redo))
	line.add_child(_divider(false))
	line.add_child(_action("Save layout", mode.save_layout))
	line.add_child(_action("Load layout", mode.load_layout_now))
	line.add_child(_action("Revert authored", mode.revert_scene_props))
	line.add_child(_action("Playtest", mode.start_playtest))
	line.add_child(_action("Close", mode.exit))
	var extras := _column(stack, true)
	extras.add_theme_constant_override("separation", 10)
	extras.add_child(_label("Overlays", 11, true))
	extras.add_child(_check("Grid", "grid"))
	extras.add_child(_check("Keep-out", "keepout"))
	extras.add_child(_check("Spacing", "spacing"))
	extras.add_child(_check("Normals", "normals"))
	extras.add_child(_check("Ignore validity", "force"))
	extras.add_child(_check("Fog preview", "fog"))
	extras.add_child(_label("Camera", 11, true))
	var views := _choice(extras, VIEWS, int(mode.get_option("view")))
	views.item_selected.connect(func(i): mode.set_option("view", i))
	var debugging := _choice(extras, DEBUG_VIEWS, int(mode.get_option("debug")))
	debugging.item_selected.connect(func(i): mode.set_option("debug", i))


func _tool_pressed(index: int) -> void:
	for other in tool_buttons.size():
		tool_buttons[other].set_pressed_no_signal(other == index)
	mode.set_tool(index)


func refresh_tools() -> void:
	for index in tool_buttons.size():
		tool_buttons[index].set_pressed_no_signal(index == int(mode.tool))


func _build_browser() -> void:
	browser = PanelContainer.new()
	browser.name = "Asset Library"
	root.add_child(browser)
	_dock(browser, Vector4(0, 0, 0, 1), Vector4(6, 86, 312, -54))
	var column := _column(browser)
	search = LineEdit.new()
	search.placeholder_text = "Search name, tag, path   ·   tag:bioluminescent   cat:geology"
	search.clear_button_enabled = true
	search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search.text_changed.connect(func(_t): fill_assets())
	column.add_child(search)
	filter = OptionButton.new()
	filter.focus_mode = Control.FOCUS_NONE
	filter.item_selected.connect(func(_i): fill_assets())
	column.add_child(filter)
	assets = ItemList.new()
	assets.icon_mode = ItemList.ICON_MODE_TOP
	assets.fixed_icon_size = Vector2i(THUMB, THUMB)
	assets.max_text_lines = 2
	assets.select_mode = ItemList.SELECT_SINGLE
	assets.auto_height = true
	assets.size_flags_vertical = Control.SIZE_EXPAND_FILL
	assets.item_selected.connect(_pick_asset)
	column.add_child(assets)
	asset_count = _label("", 11, true)
	asset_count.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(asset_count)
	column.add_child(_divider())
	var footer := _column(column, true)
	footer.add_theme_constant_override("separation", 8)
	footer.add_child(_check("Snap", "snap"))
	var step := _spin(footer, "Grid snap step", 0.25, 20.0, 0.25, float(mode.get_option("snap_step")))
	step.suffix = " m"
	step.value_changed.connect(func(v): mode.set_option("snap_step", v))
	footer.add_child(_check("Align", "align"))
	var lift := _spin(footer, "Lift along the surface normal", -8.0, 24.0, 0.05, float(mode.get_option("elevation")))
	lift.suffix = " m"
	lift.value_changed.connect(func(v): mode.set_option("elevation", v))


func _build_filter() -> void:
	filter.clear()
	filter.add_item("All categories")
	for category in library.categories_present():
		filter.add_item(String(VaelmoraAssetLibrary.CATEGORY_NAMES.get(category, "Uncategorised")))
	filter.select(0)


func fill_assets() -> void:
	if library == null or filter == null or assets == null:
		return
	var rows: Array[VaelmoraAssetEntry] = library.search(search.text)
	var category := filter.selected - 1
	if category >= 0:
		var scoped: Array[VaelmoraAssetEntry] = []
		for row in rows:
			if row.category == category:
				scoped.append(row)
		rows = scoped
	asset_rows = rows
	assets.clear()
	for row in asset_rows:
		var icon: Texture2D = thumbnails.thumbnail_for(row.path, THUMB) if thumbnails != null else null
		assets.add_item(row.display_name, icon)
	if selected_index >= 0 and selected_index < assets.item_count:
		assets.select(selected_index)
	asset_count.text = "%d assets   ·   pick one, then click the terrain   ·   %s" % [asset_rows.size(), search.text if not search.text.is_empty() else "browse"]


func _on_thumbnail(path: String, texture: Texture2D) -> void:
	if assets == null:
		return
	for index in asset_rows.size():
		if String(asset_rows[index].path) == path:
			assets.set_item_icon(index, texture)
			return


func _pick_asset(index: int) -> void:
	if index < 0 or index >= asset_rows.size():
		return
	selected_index = index
	var row: VaelmoraAssetEntry = asset_rows[index]
	mode.set_asset(row.path)
	asset_count.text = "Armed %s   ·   slope up to %.0f°   ·   keep %.1f m apart   ·   %s" % [row.display_name, row.default_max_slope_degrees, row.default_spacing_meters, row.category_name()]


func _build_inspector() -> void:
	inspector = PanelContainer.new()
	inspector.name = "Inspector"
	root.add_child(inspector)
	_dock(inspector, Vector4(1, 0, 1, 1), Vector4(-346, 86, -6, -54))
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	inspector.add_child(scroll)
	var column := _column(scroll)
	column.add_child(_heading("SELECTION"))
	inspector_body = _column(column)
	column.add_child(_divider())
	column.add_child(_heading("SCATTER BRUSH"))
	scatter_body = _column(column)
	column.add_child(_divider())
	column.add_child(_heading("ENVIRONMENT"))
	environment_body = _column(column)
	rebuild_inspector()
	rebuild_scatter()
	rebuild_environment()


func _clear(box: Control) -> void:
	for child in box.get_children():
		child.free()


func rebuild_inspector() -> void:
	if mode == null or inspector_body == null:
		return
	_clear(inspector_body)
	var rows := mode.inspector_rows()
	if rows.is_empty():
		var hint := _label("Nothing selected. With the Select tool, left click a prop; shift click adds more. Right click clears.", 11, true)
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		inspector_body.add_child(hint)
		return
	for row in rows:
		_prop_card(inspector_body, row)


func _prop_card(parent: Node, row: Dictionary) -> void:
	var uid := String(row.uid)
	var origin: Vector3 = row.position
	var scale: Vector3 = row.scale
	var rotation: Vector3 = row.rotation_degrees
	var panel := PanelContainer.new()
	parent.add_child(panel)
	var column := _column(panel)
	column.add_theme_constant_override("separation", 4)
	column.add_child(_label(String(row.label), 13))
	column.add_child(_label("%s   ·   %s   ·   slope up to %.0f°   ·   %.1f m apart" % [String(row.kind), VaelmoraAssetEntry.CATEGORY_LABELS[clampi(int(row.category), 0, VaelmoraAssetEntry.CATEGORY_LABELS.size() - 1)], float(row.slope_limit), float(row.spacing)], 11, true))
	var place := _column(column, true)
	place.add_theme_constant_override("separation", 4)
	place.add_child(_label("Position", 11, true))
	var parts := [origin.x, origin.y, origin.z]
	for axis in 3:
		var field := _spin(place, "XYZ"[axis], -400.0, 400.0, 0.05, float(parts[axis]))
		field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		field.value_changed.connect(func(v): _axis_written(uid, parts, axis, v, rotation, scale))
	column.add_child(_label("Note: x and z sit on the grid, y is the live surface height.", 10, true))
	var turn := _column(column, true)
	turn.add_theme_constant_override("separation", 4)
	turn.add_child(_label("Rotation (degrees)", 11, true))
	var rotation_parts := [rotation.x, rotation.y, rotation.z]
	for axis in 3:
		var spin := _spin(turn, ["Pitch", "Yaw", "Roll"][axis], -180.0, 180.0, 0.5, float(rotation_parts[axis]))
		spin.suffix = "°"
		spin.value_changed.connect(func(v): _rotation_written(uid, rotation_parts, axis, v, origin, scale))
	turn.add_child(_label("Size", 11, true))
	var uniform := _spin(turn, "Uniform scale", 0.05, 24.0, 0.05, (scale.x + scale.y + scale.z) / 3.0)
	uniform.value_changed.connect(func(v): mode.set_transform_absolute(uid, origin, rotation, Vector3.ONE * v))
	var shown := CheckBox.new()
	shown.text = "In the level"
	shown.button_pressed = bool(row.visible)
	shown.focus_mode = Control.FOCUS_NONE
	shown.toggled.connect(func(on): mode.set_visible_uid(uid, on))
	column.add_child(shown)
	var actions := _column(column, true)
	actions.add_child(_action("Solo", func(): mode.select_uid(uid)))
	actions.add_child(_action("Duplicate", func(): _with_only(uid, mode.duplicate_selection)))
	actions.add_child(_action("Delete", func(): mode.delete_uid(uid)))


func _with_only(uid: String, handler: Callable) -> void:
	mode.select_uid(uid)
	handler.call()


func _axis_written(uid: String, parts: Array, axis: int, value: float, rotation: Vector3, scale: Vector3) -> void:
	var next := parts.duplicate()
	next[axis] = value
	mode.set_transform_absolute(uid, Vector3(float(next[0]), float(next[1]), float(next[2])), rotation, scale)


func _rotation_written(uid: String, parts: Array, axis: int, value: float, origin: Vector3, scale: Vector3) -> void:
	var next := parts.duplicate()
	next[axis] = value
	mode.set_transform_absolute(uid, origin, Vector3(float(next[0]), float(next[1]), float(next[2])), scale)


func rebuild_scatter() -> void:
	if mode == null or scatter_body == null:
		return
	_clear(scatter_body)
	var params := mode.scatter.params_from_dict(mode.scatter_params)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 3)
	scatter_body.add_child(grid)
	_scatter_field(grid, "Radius", 1.0, 120.0, 0.5, params.radius, " m", "radius")
	_scatter_field(grid, "Density", 0.0, 200.0, 0.5, params.density_per_100m2, " /100 m²", "density_per_100m2")
	_scatter_field(grid, "Min spacing", 0.2, 30.0, 0.1, params.min_spacing, " m", "min_spacing")
	_scatter_field(grid, "Cap", 1.0, 2000.0, 1.0, float(params.max_instances), "", "max_instances")
	_scatter_field(grid, "Yaw jitter", 0.0, 360.0, 1.0, params.rotation_jitter_degrees, "°", "rotation_jitter_degrees")
	_scatter_field(grid, "Tilt jitter", 0.0, 30.0, 0.5, params.tilt_jitter_degrees, "°", "tilt_jitter_degrees")
	_scatter_field(grid, "Scale min", 0.05, 8.0, 0.05, params.scale_min, "×", "scale_min")
	_scatter_field(grid, "Scale max", 0.05, 8.0, 0.05, params.scale_max, "×", "scale_max")
	_scatter_field(grid, "Slope limit", 1.0, 89.0, 1.0, params.max_slope_degrees, "°", "max_slope_degrees")
	_scatter_field(grid, "Lift", -4.0, 8.0, 0.05, params.elevation_offset, " m", "elevation_offset")
	_scatter_field(grid, "Clumping", 0.0, 1.0, 0.01, params.clustering, "", "clustering")
	_scatter_field(grid, "Seed", 0.0, 999999.0, 1.0, float(params.seed_value), "", "seed_value")
	var options := _column(scatter_body, true)
	var rect := CheckBox.new()
	rect.text = "Rectangle"
	rect.button_pressed = int(params.shape) != VaelmoraScatterBrush.SHAPE_DISC
	rect.focus_mode = Control.FOCUS_NONE
	rect.toggled.connect(func(on): _write_scatter("shape", VaelmoraScatterBrush.SHAPE_RECT if on else VaelmoraScatterBrush.SHAPE_DISC))
	options.add_child(rect)
	var settle := CheckBox.new()
	settle.text = "Lean with the surface"
	settle.button_pressed = bool(params.align_to_slope)
	settle.focus_mode = Control.FOCUS_NONE
	settle.toggled.connect(func(on): _write_scatter("align_to_slope", on))
	options.add_child(settle)
	var snap := CheckBox.new()
	snap.text = "Grid"
	snap.button_pressed = float(params.snap_to_grid) > 0.0
	snap.focus_mode = Control.FOCUS_NONE
	snap.toggled.connect(func(on): _write_scatter("snap_to_grid", 4.0 if on else 0.0))
	options.add_child(snap)
	var row := _column(scatter_body, true)
	row.add_child(_action("New seed", randomise_seed))
	row.add_child(_action("Scatter at cursor", apply_scatter))
	scatter_detail = _label("", 11, true)
	scatter_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	scatter_body.add_child(scatter_detail)
	_scatter_estimate()


func _scatter_field(grid: Control, text: String, minimum: float, maximum: float, step: float, value: float, suffix: String, key: String) -> void:
	grid.add_child(_label(text, 11, true))
	var field := _spin(grid, "%s for the scatter brush" % text, minimum, maximum, step, value)
	field.suffix = suffix
	field.value_changed.connect(func(v): _write_scatter(key, v))


func _write_scatter(key: String, value) -> void:
	mode.scatter_params[key] = value
	_scatter_estimate()


func _scatter_estimate() -> void:
	if scatter_detail == null:
		return
	var center := _cursor_center()
	var table: Array = mode.scatter_params.get("weight_table", [])
	var recipe := "%d asset%s" % [table.size(), "" if table.size() == 1 else "s"]
	if table.is_empty():
		recipe = "the armed prop" if not mode.current_asset.is_empty() else "nothing, so it will find nothing"
	scatter_detail.text = "Recipe uses %s   ·   about %d instances in this patch" % [recipe, mode.scatter_preview_count(center)]


func _cursor_center() -> Vector3:
	var point: Vector3 = mode.cursor.get("point", Vector3.INF)
	return point if point.is_finite() else mode.rig.ground_point()


func randomise_seed() -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	_write_scatter("seed_value", rng.randi_range(0, 999999))


func apply_scatter() -> void:
	mode.scatter_at(_cursor_center())


func rebuild_environment() -> void:
	if mode == null or environment_body == null:
		return
	_clear(environment_body)
	var settings := mode.tuner.snapshot()
	for group in mode.tuner.groups:
		var heading := _label(String(mode.tuner.names.get(group, String(group))), 12)
		heading.add_theme_color_override("font_color", VaelmoraColorBible.ACCENT_SECONDARY)
		environment_body.add_child(heading)
		var rows := _column(environment_body)
		for key in mode.tuner.fields.get(group, {}):
			_environment_row(rows, group, String(key), settings.get(group, {}))
		environment_body.add_child(_divider())


func _environment_row(parent: Node, group: StringName, key: String, values: Dictionary) -> void:
	var spec := mode.tuner.spec_for(group, key)
	var caption := String(spec.get("label", key.capitalize()))
	var current = values.get(key, mode.tuner.get_value(group, key))
	var row := _column(parent, true)
	row.add_theme_constant_override("separation", 4)
	match String(spec.get("kind", "float")):
		"bool":
			var box := CheckBox.new()
			box.text = caption
			box.button_pressed = bool(current)
			box.focus_mode = Control.FOCUS_NONE
			box.toggled.connect(func(on): mode.tuner.set_value(group, key, on))
			row.add_child(box)
		"color":
			row.add_child(_label(caption, 11, true))
			var swatch := ColorPickerButton.new()
			swatch.color = current if current is Color else Color.WHITE
			swatch.custom_minimum_size = Vector2(104, 0)
			swatch.focus_mode = Control.FOCUS_NONE
			swatch.color_changed.connect(func(c): mode.tuner.set_value(group, key, c))
			row.add_child(swatch)
		"enum":
			row.add_child(_label(caption, 11, true))
			var picker := OptionButton.new()
			for option in spec.get("options", []):
				picker.add_item(String(option))
			picker.select(clampi(int(current), 0, maxi(0, picker.item_count - 1)))
			picker.focus_mode = Control.FOCUS_NONE
			picker.item_selected.connect(func(i): mode.tuner.set_value(group, key, i))
			row.add_child(picker)
		_:
			row.add_child(_label(caption, 11, true))
			var field := _spin(row, caption, float(spec.get("min", 0.0)), float(spec.get("max", 100.0)), float(spec.get("step", 0.01)), float(current))
			field.suffix = String(spec.get("unit", ""))
			field.value_changed.connect(func(v): mode.tuner.set_value(group, key, v))


func _build_status() -> void:
	status = PanelContainer.new()
	status.name = "Status"
	root.add_child(status)
	_dock(status, Vector4(0, 1, 1, 1), Vector4(6, -48, -6, -6))
	var row := _column(status, true)
	row.add_theme_constant_override("separation", 14)
	readout = _label("", 12)
	readout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(readout)
	detail = _label("", 12, true)
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(detail)
	message = _label("", 12)
	message.add_theme_color_override("font_color", VaelmoraColorBible.ACCENT)
	message.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(message)
	row.add_child(_action("Keys  /", toggle_legend))


func _build_legend() -> void:
	legend = PanelContainer.new()
	legend.name = "Legend"
	legend.visible = false
	root.add_child(legend)
	_dock(legend, Vector4(0.5, 0.5, 0.5, 0.5), Vector4(-340, -168, 340, 168))
	var column := _column(legend)
	column.add_child(_heading("CONSTRUCTION MODE KEYS"))
	column.add_child(_label(LEGEND, 12))


func _on_notice(text: String) -> void:
	if message != null:
		message.text = text


func _on_selection(_uids: Array[String]) -> void:
	rebuild_inspector()
	refresh_tools()


func _on_cursor(_info: Dictionary) -> void:
	refresh_status()


func _on_state(next: int) -> void:
	visible = next == VaelmoraConstructionMode.State.CONSTRUCTION
	if visible:
		refresh_tools()
		rebuild_inspector()


func refresh_status() -> void:
	if mode == null or readout == null:
		return
	var info := mode.readout()
	var point: Vector3 = info.get("position", Vector3.INF)
	var region: Vector2i = info.get("region", Vector2i.ZERO)
	var texel: Vector2i = info.get("texel", Vector2i.ZERO)
	var target := String(info.get("target", ""))
	if point.is_finite():
		readout.text = "x %.2f   y %.2f   z %.2f   ·   %.1f° slope   ·   region %d,%d   ·   texel %d,%d   ·   %s" % [point.x, point.y, point.z, float(info.get("slope", 0.0)), region.x, region.y, texel.x, texel.y, String(info.get("source", "miss"))]
	else:
		readout.text = "No surface under the cursor   ·   %s" % String(info.get("source", "miss"))
	detail.text = "%s tool   ·   %d placed   ·   %d records   ·   %.0f m across%s" % [String(info.get("tool", "")), int(info.get("placed", 0)), int(info.get("records", 0)), float(info.get("camera", 0.0)), "   ·   on " + target.get_file() if not target.is_empty() else ""]
