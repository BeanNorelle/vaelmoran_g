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
			VaelmoraItemGlyphs.draw(self, VaelmoraItems.SLOT_GLYPH[ref.key], glyph_box, P.TEXT_FAINT * Color(1, 1, 1, 0.55), 1.0)
		return

	var d := VaelmoraItems.def(s.id)
	if covered():
		# Taken up by an item worn in another slot: its glyph, faint, with a
		# short link tick on the top edge.
		VaelmoraItemGlyphs.draw(self, d.icon, glyph_box, Color(P.MYCELIUM_WHITE, 0.3), 1.2)
		draw_line(Vector2(size.x * 0.5 - 5, 3), Vector2(size.x * 0.5 + 5, 3), Color(border, 0.8), 1.0)
		return
	var tint := P.MYCELIUM_WHITE
	if s.taint > 0.0:
		tint = P.MYCELIUM_WHITE.lerp(P.MUTED_CRIMSON, 0.55)
	elif selected:
		tint = P.MYCELIUM_WHITE.lerp(P.BIO_TEAL, 0.35)
	VaelmoraItemGlyphs.draw(self, d.icon, glyph_box, tint, 1.4)

	var font := get_theme_default_font()
	if s.count > 1:
		var txt := str(s.count)
		var fs := 12
		var w := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_string(font, Vector2(size.x - w - 5, size.y - 5), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, P.TEXT_MUTED)

	# Condition of worn gear: a hairline along the bottom, amber once it is worn.
	if d.category in ["gear", "tool"] and s.wear < 0.999:
		var bar := Rect2(4, size.y - 2.5, (size.x - 8) * s.wear, 1.0)
		draw_rect(bar, P.AMBER if s.wear < 0.4 else Color(P.MYCELIUM_WHITE, 0.35))

	if s.taint > 0.0:
		draw_circle(Vector2(size.x - 7, 7), 2.5, P.MUTED_CRIMSON)
	elif inventory.is_low(s.id):
		draw_circle(Vector2(size.x - 7, 7), 2.5, P.AMBER)


class _Ghost extends Control:
	var kind := ""
	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(VaelmoraInventoryPalette.ABYSSAL_BLACK, 0.7))
		draw_rect(Rect2(Vector2.ZERO, size).grow(-0.5), VaelmoraInventoryPalette.BIO_TEAL, false, 1.0)
		VaelmoraItemGlyphs.draw(self, kind, Rect2(Vector2.ZERO, size).grow(-size.x * 0.2), VaelmoraInventoryPalette.MYCELIUM_WHITE, 1.4)
