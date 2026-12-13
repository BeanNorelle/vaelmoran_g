extends Control
class_name VaelmoraInventorySlot

# One square in the pack grid or on the kit. Draws itself (no textures) and
# handles select, double-click and drag-and-drop; the screen owns the data.

signal picked(slot: VaelmoraInventorySlot)
signal activated(slot: VaelmoraInventorySlot)
signal dropped(from: Dictionary, to: Dictionary)

const P := preload("res://ui/inventory/inventory_palette.gd")

var inventory: VaelmoraInventory
var ref: Dictionary
var selected := false
var _hover := false


func setup(inv: VaelmoraInventory, where: Dictionary, size_px: float) -> void:
	inventory = inv
	ref = where
	custom_minimum_size = Vector2(size_px, size_px)
	focus_mode = Control.FOCUS_ALL
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_entered.connect(_set_hover.bind(true))
	mouse_exited.connect(_set_hover.bind(false))
	focus_entered.connect(func(): picked.emit(self))


func _set_hover(on: bool) -> void:
	_hover = on
	queue_redraw()


# A gear slot covered by a multi-slot item shows, and acts on, that item.
func stack() -> Variant:
	return inventory.get_at(inventory.resolve(ref))


func covered() -> bool:
	return inventory.resolve(ref) != ref


func _get_tooltip(_at_position: Vector2) -> String:
	var s: Variant = stack()
	if covered():
		return "Covered by %s" % VaelmoraItems.def(s.id).name if s != null else "Covered slot"
	if s == null:
		return VaelmoraItems.SLOT_LABEL.get(ref.key, "Empty slot") if ref.area == "gear" else "Empty pack slot"
	var d := VaelmoraItems.def(s.id)
	var lines := PackedStringArray([d.name])
	if s.count > 1:
		lines.append("%d carried" % inventory.total_of(s.id))
	if inventory.is_low(s.id):
		lines.append("Low supply — %d carried" % inventory.total_of(s.id))
	if s.taint > 0.0:
		lines.append("Contaminated")
	return "\n".join(lines)


func _gui_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
		grab_focus()
		picked.emit(self)
		if mb.double_click:
			activated.emit(self)
		accept_event()
	elif event.is_action_pressed("ui_accept"):
		activated.emit(self)
		accept_event()


func _get_drag_data(_at: Vector2) -> Variant:
	var s: Variant = stack()
	if s == null:
		return null
	var ghost := Control.new()
	var icon := _Ghost.new()
	icon.kind = VaelmoraItems.def(s.id).icon
	icon.size = size
	icon.position = -size * 0.5
	ghost.add_child(icon)
	set_drag_preview(ghost)
	return {"vaelmora_item": true, "ref": inventory.resolve(ref)}


func _can_drop_data(_at: Vector2, data: Variant) -> bool:
	if not (data is Dictionary and data.get("vaelmora_item", false)):
		return false
	return inventory.accepts(ref, inventory.get_at(data.ref)) and inventory.accepts(data.ref, stack())


func _drop_data(_at: Vector2, data: Variant) -> void:
	dropped.emit(data.ref, ref)


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	var s: Variant = stack()
	draw_rect(r, P.SLOT_FILL)
	var border := P.CAVERN_SLATE
	if _hover:
		border = P.CAVERN_SLATE.lerp(P.MYCELIUM_WHITE, 0.25)
	if selected:
		draw_rect(r.grow(-1), Color(P.BIO_TEAL, 0.07))
		border = P.BIO_TEAL
	draw_rect(r.grow(-0.5), border, false, 1.0)
	# Chitin notch: a short inner tick on one corner, so slots read as worked
	# shell rather than a spreadsheet cell.
	draw_line(Vector2(3, size.y - 3), Vector2(9, size.y - 3), Color(border, 0.55), 1.0)

	var glyph_box := r.grow(-size.x * 0.2)
	if s == null:
		if ref.area == "gear":
			VaelmoraItemGlyphs.draw(self, VaelmoraItems.SLOT_GLYPH[ref.key], glyph_box, Color(P.TEXT_FAINT, 0.3), 1.0)
		return

	var d := VaelmoraItems.def(s.id)
	if ref.area == "pack":
		var edge := _category_color(d.category)
		draw_rect(Rect2(1, 1, 2, size.y - 2), Color(edge, 0.8))
	if covered():
		# Small lock state makes it clear this slot is unavailable under the tunic.
		var cx := size.x * 0.5
		var cy := size.y * 0.5
		draw_arc(Vector2(cx, cy - 4), 6, PI, TAU, 16, Color(P.TEXT_MUTED, 0.8), 1.6)
		draw_rect(Rect2(cx - 9, cy - 4, 18, 15), Color(P.CAVERN_SLATE, 0.45))
		draw_rect(Rect2(cx - 8.5, cy - 3.5, 17, 14), Color(P.TEXT_MUTED, 0.75), false, 1.0)
		draw_circle(Vector2(cx, cy + 2), 1.5, P.MYCELIUM_WHITE)
		return
	var tint := P.MYCELIUM_WHITE
	if s.taint > 0.0:
		tint = P.MYCELIUM_WHITE.lerp(P.MUTED_CRIMSON, 0.55)
	elif selected:
		tint = P.MYCELIUM_WHITE.lerp(P.BIO_TEAL, 0.35)
	var thumbnail: Texture2D = d.get("thumbnail")
	if thumbnail != null:
		draw_texture_rect(thumbnail, glyph_box, false, tint)
	else:
		VaelmoraItemGlyphs.draw(self, d.icon, glyph_box, tint, 1.4)

	var font := get_theme_default_font()
	if s.count > 1:
		var txt := str(s.count)
		var fs := 12
		var w := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_string(font, Vector2(size.x - w - 5, size.y - 5), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, P.TEXT_MUTED)

	# Condition of worn gear: a readable wear bar, amber and red when low.
	if d.category in ["gear", "tool"] and s.wear < 0.999:
		var bar := Rect2(4, size.y - 4, (size.x - 8) * s.wear, 3.0)
		var wear_color := P.MUTED_CRIMSON if s.wear < 0.2 else (P.AMBER if s.wear < 0.4 else Color(P.MYCELIUM_WHITE, 0.5))
		draw_rect(Rect2(4, size.y - 4, size.x - 8, 3.0), Color(P.CAVERN_SLATE, 0.7))
		draw_rect(bar, wear_color)

	if s.taint > 0.0:
		draw_circle(Vector2(size.x - 7, 7), 2.5, P.MUTED_CRIMSON)
	elif inventory.is_low(s.id):
		draw_circle(Vector2(size.x - 7, 7), 2.5, P.AMBER)


func _category_color(category: String) -> Color:
	match category:
		"gear": return P.BIO_TEAL
		"tool": return P.AMBER
		"food": return Color("9DBB84")
		"fuel": return Color("D1A75E")
		"medicine": return Color("B8879A")
		"guano": return Color("A88768")
		_: return Color("9EABB1")


class _Ghost extends Control:
	var kind := ""
	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(VaelmoraInventoryPalette.ABYSSAL_BLACK, 0.7))
		draw_rect(Rect2(Vector2.ZERO, size).grow(-0.5), VaelmoraInventoryPalette.BIO_TEAL, false, 1.0)
		VaelmoraItemGlyphs.draw(self, kind, Rect2(Vector2.ZERO, size).grow(-size.x * 0.2), VaelmoraInventoryPalette.MYCELIUM_WHITE, 1.4)
