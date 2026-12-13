extends CanvasLayer

# Survival HUD. Only two meters are always on screen: lantern fuel and satiety.
# Health, guano load and stamina appear only while they matter. Styled from the
# inventory colour bible so the two screens read as one interface.

const P := preload("res://ui/inventory/inventory_palette.gd")
const HURT_SHOW_SECONDS := 6.0

var walker: Node
var survival: Node

var _rows := {}
var _prompt_box: PanelContainer
var _prompt_action: Label
var _prompt_info: Label
var _toasts: VBoxContainer
var _flash: ColorRect
var _subtitle: Label
var _subtitle_tween: Tween


func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	survival = get_node("/root/Survival")
	survival.toast.connect(_on_toast)
	survival.hurt.connect(_on_hurt)

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_flash = ColorRect.new()
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash.material = _vignette()
	_flash.modulate.a = 0.0
	root.add_child(_flash)

	var meters := VBoxContainer.new()
	meters.add_theme_constant_override("separation", 7)
	meters.anchor_top = 1.0
	meters.anchor_bottom = 1.0
	meters.offset_left = 26
	meters.offset_bottom = -24
	meters.grow_vertical = Control.GROW_DIRECTION_BEGIN
	root.add_child(meters)
	# Contextual rows sit above the two permanent ones.
	for key in ["swarm", "spores", "stamina", "guano", "health", "lantern", "satiety"]:
		meters.add_child(_meter_row(key))

	_prompt_box = PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(P.ABYSSAL_BLACK, 0.72)
	style.border_color = Color(P.CAVERN_SLATE, 0.9)
	style.set_border_width_all(1)
	style.set_corner_radius_all(2)
	style.content_margin_left = 16
	style.content_margin_right = 16
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	_prompt_box.add_theme_stylebox_override("panel", style)
	_prompt_box.anchor_left = 0.5
	_prompt_box.anchor_right = 0.5
	_prompt_box.anchor_top = 1.0
	_prompt_box.anchor_bottom = 1.0
	_prompt_box.offset_bottom = -64
	_prompt_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_prompt_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_prompt_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pv := VBoxContainer.new()
	pv.add_theme_constant_override("separation", 2)
	_prompt_action = _label(15, P.MYCELIUM_WHITE)
	_prompt_info = _label(12, P.TEXT_MUTED)
	_prompt_action.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pv.add_child(_prompt_action)
	pv.add_child(_prompt_info)
	_prompt_box.add_child(pv)
	_prompt_box.visible = false
	root.add_child(_prompt_box)

	# Spoken lines, low and centred above the interaction prompt. A gentle
	# slant sets her voice apart from the system's toasts at the top.
	_subtitle = _label(17, Color(P.MYCELIUM_WHITE, 0.95))
	var voice_font := FontVariation.new()
	voice_font.base_font = ThemeDB.fallback_font
	voice_font.variation_transform = Transform2D(Vector2(1.0, 0.0), Vector2(0.18, 1.0), Vector2.ZERO)
	_subtitle.add_theme_font_override("font", voice_font)
	_subtitle.add_theme_constant_override("outline_size", 6)
	_subtitle.add_theme_color_override("font_outline_color", Color(P.ABYSSAL_BLACK, 0.9))
	_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_subtitle.anchor_left = 0.5
	_subtitle.anchor_right = 0.5
	_subtitle.anchor_top = 1.0
	_subtitle.anchor_bottom = 1.0
	_subtitle.offset_bottom = -150
	_subtitle.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_subtitle.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_subtitle.modulate.a = 0.0
	root.add_child(_subtitle)

	_toasts = VBoxContainer.new()
	_toasts.anchor_left = 0.5
	_toasts.anchor_right = 0.5
	_toasts.offset_top = 30
	_toasts.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_toasts.add_theme_constant_override("separation", 4)
	_toasts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_toasts)


## The nearest stirred swarm's agitation. Shown only near a roost or while a
## swarm is stirred.
func set_swarm(fraction: float, text: String, show: bool) -> void:
	_set_row("swarm", fraction, text, P.MUTED_CRIMSON if fraction >= 0.75 else P.AMBER, show)


## Shows a spoken line as a subtitle; "" fades it out.
func set_subtitle(text: String) -> void:
	if _subtitle_tween != null:
		_subtitle_tween.kill()
	_subtitle_tween = create_tween()
	if text == "":
		_subtitle_tween.tween_property(_subtitle, "modulate:a", 0.0, 0.5)
		return
	if _subtitle.modulate.a > 0.05 and _subtitle.text != text:
		_subtitle_tween.tween_property(_subtitle, "modulate:a", 0.0, 0.2)
	_subtitle_tween.tween_callback(func() -> void: _subtitle.text = text)
	_subtitle_tween.tween_property(_subtitle, "modulate:a", 1.0, 0.3)


func set_prompt(action: String, info: String) -> void:
	_prompt_box.visible = action != ""
	_prompt_action.text = action
	_prompt_info.text = info
	_prompt_info.visible = info != ""


func _process(_delta: float) -> void:
	# The inventory pauses the game and covers the screen; step aside for it.
	var inv := get_node_or_null(^"/root/Inventory")
	visible = not (inv != null and inv.is_open())
	var s := survival
	var now := Time.get_ticks_msec() / 1000.0
	var fuel: float = s.fuel_fraction()
	var mode: String = s.LANTERN_NAME[s.lantern]
	if s.lantern != 0 and s.tank_ml <= 0.0:
		mode = "Dry"
	_set_row("lantern", fuel, "%d ml  ·  %s  [L]" % [roundi(s.tank_ml), mode],
		P.AMBER if fuel < 0.25 else P.BIO_TEAL, true)
	var cold: float = s.cold_hunger()
	_set_row("satiety", s.satiety / 100.0, "%d%%%s" % [roundi(s.satiety), "  ·  cold, hunger +%d%%" % roundi(cold * 100.0) if cold > 0.01 else ""],
		P.MUTED_CRIMSON if s.satiety <= 0.0 else (P.AMBER if s.satiety < 25.0 else Color(P.MYCELIUM_WHITE, 0.7)), true)
	var hurt_recently: bool = now - s.last_hurt_time < HURT_SHOW_SECONDS
	_set_row("health", s.health / s.max_health, "%d%%" % roundi(s.health / s.max_health * 100.0),
		P.MUTED_CRIMSON, s.health < s.max_health - 0.5 or hurt_recently)
	var kg: float = s.guano_kg()
	var cap: float = s.guano_capacity()
	_set_row("guano", kg / cap, "%.1f / %.0f kg  ·  %d%% slower" % [kg, cap, roundi((1.0 - s.move_factor()) * 100.0)],
		P.AMBER if kg >= cap * 0.85 else Color(P.MYCELIUM_WHITE, 0.7), kg > 0.0)
	var filter_text := "  ·  filtered %d%%" % roundi(s.filtration() * 100.0) if s.filtration() > 0.0 else ""
	_set_row("spores", s.spores / 100.0, "%d%%%s" % [roundi(s.spores), filter_text],
		P.MUTED_CRIMSON if s.spores >= 80.0 else (P.AMBER if s.spores >= s.SPORE_HARM_AT else Color(P.MYCELIUM_WHITE, 0.7)), s.spores > 0.5)
	var stamina: float = walker.get("stamina") if walker != null else 100.0
	_set_row("stamina", stamina / 100.0, "%d%%" % roundi(stamina), Color(P.MYCELIUM_WHITE, 0.55), stamina < 99.0)


# ----------------------------------------------------------------- meters

func _meter_row(key: String) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var name_label := _label(10, P.TEXT_MUTED)
	name_label.text = key.to_upper()
	name_label.custom_minimum_size.x = 64
	var f := FontVariation.new()
	f.base_font = ThemeDB.fallback_font
	f.spacing_glyph = 2
	name_label.add_theme_font_override("font", f)
	var bar := _Bar.new()
	bar.custom_minimum_size = Vector2(150, 3)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var value := _label(12, P.TEXT_MUTED)
	row.add_child(name_label)
	row.add_child(bar)
	row.add_child(value)
	_rows[key] = {"row": row, "bar": bar, "value": value}
	return row


func _set_row(key: String, fraction: float, text: String, colour: Color, show: bool) -> void:
	var r: Dictionary = _rows[key]
	r.row.visible = show
	if not show:
		return
	r.bar.fraction = fraction
	r.bar.colour = colour
	r.bar.queue_redraw()
	r.value.text = text


# ----------------------------------------------------------------- toasts

func _on_toast(text: String, colour: Color) -> void:
	var l := _label(14, colour)
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_constant_override("outline_size", 5)
	l.add_theme_color_override("font_outline_color", Color(P.ABYSSAL_BLACK, 0.85))
	_toasts.add_child(l)
	while _toasts.get_child_count() > 3:
		_toasts.get_child(0).free()
	var t := create_tween()
	t.tween_interval(3.6)
	t.tween_property(l, "modulate:a", 0.0, 0.8)
	t.tween_callback(l.queue_free)


func _on_hurt(amount: float) -> void:
	_flash.modulate.a = clampf(_flash.modulate.a + amount * 0.12, 0.0, 0.55)
	var t := create_tween()
	t.tween_property(_flash, "modulate:a", 0.0, 0.7)


# ---------------------------------------------------------------- helpers

func _label(size_px: int, colour: Color) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_color", colour)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _vignette() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """shader_type canvas_item;
uniform vec4 tint : source_color = vec4(0.651, 0.365, 0.384, 1.0);
void fragment() {
	float edge = smoothstep(0.35, 0.95, length(UV - 0.5) * 1.5);
	COLOR = vec4(tint.rgb, edge * 0.7);
}"""
	var m := ShaderMaterial.new()
	m.shader = sh
	return m


class _Bar extends Control:
	var fraction := 0.0
	var colour := Color.WHITE
	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.255, 0.298, 0.314, 0.7))
		draw_rect(Rect2(Vector2.ZERO, Vector2(size.x * clampf(fraction, 0.0, 1.0), size.y)), colour)
