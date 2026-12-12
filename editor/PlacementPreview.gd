extends Node3D
class_name VaelmoraPlacementPreview

# Ghost instance and the transient line overlay. Nothing here ever touches a
# prop's own material: validity colour lives on a throwaway override material so
# the Vaelmora asset look cannot be edited away by accident.
enum Validity { VALID, SPACING, SLOPE, KEEPOUT, OVERLAP, OUT_OF_BOUNDS }

var ghost: Node3D
var ghost_path := ""
var ghost_material: StandardMaterial3D
var overlay: MeshInstance3D
var lines := ImmediateMesh.new()
var dirty := true

var grid_step := 2.0
var grid_centre := Vector3.ZERO
var grid_radius := 60.0
var show_grid := true
var selection: Array[Dictionary] = []
var circles: Array[Dictionary] = []
var arrows: Array[Dictionary] = []
var height_probe := Callable()


func _ready() -> void:
	overlay = MeshInstance3D.new()
	overlay.name = "Overlay"
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.no_depth_test = true
	material.render_priority = 100
	overlay.material_override = material
	overlay.mesh = lines
	overlay.extra_cull_margin = 8192.0
	overlay.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(overlay)


func set_asset(path: String, factory: VaelmoraPropFactory) -> void:
	if path != ghost_path:
		_clear_ghost()
		ghost_path = path
		var packed := factory.scene(path)
		if packed == null:
			return
		ghost = packed.instantiate() as Node3D
		if ghost == null:
			return
		ghost.name = "Ghost"
		add_child(ghost)
		# A ghost must be invisible to physics or it becomes the pick target and
		# blocks every subsequent ray.
		for body in ghost.find_children("*", "CollisionObject3D", true, false):
			if is_instance_valid(body):
				body.free()
		ghost_material = StandardMaterial3D.new()
		ghost_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		ghost_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		ghost_material.cull_mode = BaseMaterial3D.CULL_DISABLED
		ghost_material.no_depth_test = true
		ghost_material.render_priority = 99
		ghost_material.emission_enabled = true
		ghost_material.emission_energy_multiplier = 1.4
		for mesh in ghost.find_children("*", "MeshInstance3D", true, false):
			var instance := mesh as MeshInstance3D
			instance.material_override = ghost_material
			instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	set_validity(Validity.VALID)


func _clear_ghost() -> void:
	if ghost != null and is_instance_valid(ghost):
		ghost.free()
	ghost = null
	ghost_path = ""


func set_ghost_transform(value: Transform3D) -> void:
	if ghost:
		ghost.global_transform = value


func set_validity(kind: int) -> void:
	var color := VaelmoraColorBible.VALID if kind == Validity.VALID else VaelmoraColorBible.INVALID
	if ghost_material:
		ghost_material.albedo_color = Color(color, 0.34 if kind == Validity.VALID else 0.42)
		ghost_material.emission = Color(color, 1.0)
		ghost_material.emission_energy_multiplier = 0.55 if kind == Validity.VALID else 1.1


func status_for(kind: int) -> String:
	match kind:
		Validity.VALID: return "placement valid"
		Validity.SPACING: return "too close to another asset"
		Validity.SLOPE: return "slope exceeds asset limit"
		Validity.KEEPOUT: return "inside a protected route or entrance"
		Validity.OVERLAP: return "interpenetrates existing collision"
		_: return "outside the authored region"


func draw_grid(centre: Vector3, radius: float, step: float) -> void:
	grid_step = step
	grid_centre = centre
	grid_radius = radius
	show_grid = true
	dirty = true


func draw_selection(entries: Array[Dictionary]) -> void:
	selection = entries
	dirty = true


func draw_circles(entries: Array[Dictionary]) -> void:
	circles = entries
	dirty = true


func draw_arrows(entries: Array[Dictionary]) -> void:
	arrows = entries
	dirty = true


func rebuild() -> void:
	dirty = false
	lines.clear_surfaces()
	if show_grid:
		_surface()
		_grid()
		lines.surface_end()
	if not selection.is_empty() or not circles.is_empty() or not arrows.is_empty():
		_surface()
		for entry in selection:
			_box(entry.get("transform", Transform3D.IDENTITY), entry.get("half", Vector3.ONE), entry.get("color", VaelmoraColorBible.SELECTION))
		for entry in circles:
			_circle(entry.get("position", Vector3.ZERO), float(entry.get("radius", 1.0)), entry.get("color", VaelmoraColorBible.ACCENT), int(entry.get("segments", 48)))
		for entry in arrows:
			_arrow(entry.get("position", Vector3.ZERO), entry.get("direction", Vector3.UP), entry.get("color", VaelmoraColorBible.WARNING))
		_closed()


func _surface() -> void:
	lines.surface_begin(Mesh.PRIMITIVE_LINES)


func _closed() -> void:
	lines.surface_end()


func _line(a: Vector3, b: Vector3, color: Color) -> void:
	lines.surface_set_color(color)
	lines.surface_add_vertex(a)
	lines.surface_set_color(color)
	lines.surface_add_vertex(b)


func _grid() -> void:
	var span := ceilf(grid_radius / grid_step) * grid_step
	var base := Vector3(floorf(grid_centre.x / grid_step) * grid_step, 0.0, floorf(grid_centre.z / grid_step) * grid_step)
	var height := 0.06
	for i in range(int(-span), int(span) + 1):
		var major := is_equal_approx(fmod(absf(base.x + i * grid_step), grid_step * 5.0), 0.0)
		var color := VaelmoraColorBible.GRID_MAJOR if major else VaelmoraColorBible.GRID
		var offset := float(i) * grid_step
		var a := Vector3(base.x + offset, 0.0, base.z - span * grid_step)
		var b := Vector3(base.x + offset, 0.0, base.z + span * grid_step)
		_line(Vector3(a.x, _height(a) + height, a.z), Vector3(b.x, _height(b) + height, b.z), color)
		var c := Vector3(base.x - span * grid_step, 0.0, base.z + offset)
		var d := Vector3(base.x + span * grid_step, 0.0, base.z + offset)
		_line(Vector3(c.x, _height(c) + height, c.z), Vector3(d.x, _height(d) + height, d.z), color)


func _box(transform: Transform3D, half: Vector3, color: Color) -> void:
	var corners: Array[Vector3] = []
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				corners.append(transform * Vector3(sx * half.x, sy * half.y, sz * half.z))
	var pairs := [[0, 1], [2, 3], [4, 5], [6, 7], [0, 2], [1, 3], [4, 6], [5, 7], [0, 4], [1, 5], [2, 6], [3, 7]]
	for pair in pairs:
		_line(corners[pair[0]], corners[pair[1]], color)


func _circle(centre: Vector3, radius: float, color: Color, segments: int) -> void:
	var previous := Vector3.INF
	for i in segments + 1:
		var angle := TAU * float(i) / float(segments)
		var point := Vector3(centre.x + cos(angle) * radius, 0.0, centre.z + sin(angle) * radius)
		point.y = _height(point) + 0.09
		if previous != Vector3.INF:
			_line(previous, point, color)
		previous = point


func _arrow(origin: Vector3, direction: Vector3, color: Color) -> void:
	var tip := origin + direction * 1.6
	_line(origin, tip, color)
	for axis in [Vector3.RIGHT, Vector3.FORWARD]:
		var side := direction.cross(axis)
		if side.length_squared() < 0.01:
			continue
		side = side.normalized() * 0.22
		_line(tip, tip - direction * 0.4 + side, color)
		_line(tip, tip - direction * 0.4 - side, color)


func _height(point: Vector3) -> float:
	return height_probe.call(point) if height_probe.is_valid() else point.y


func _process(_delta: float) -> void:
	if dirty:
		rebuild()


func cleanup() -> void:
	_clear_ghost()
	selection.clear()
	circles.clear()
	arrows.clear()
	dirty = true
