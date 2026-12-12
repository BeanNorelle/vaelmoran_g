@tool
extends Node

# Every cyan cluster instances the same teal cap asset with one shared material,
# so they tint, breathe and catch light identically. Duplicate each surface and
# drive hue, tempo and phase from the mesh's own world position so the variation
# is stable across runs without hand-authoring ten materials.

@export var roots: Array[NodePath] = []
@export_range(0.0, 0.3, 0.001) var hue_swing := 0.055
@export_range(0.0, 0.6, 0.001) var saturation_lift := 0.2
@export_range(0.0, 0.4, 0.001) var value_swing := 0.12
@export var tempo_range := Vector2(0.62, 1.55)
@export var strength_range := Vector2(0.82, 1.16)


func _ready() -> void:
	var targets: Array[Node] = []
	if roots.is_empty():
		var scene := get_tree().current_scene
		targets.append(scene if scene else get_parent())
	else:
		for path: NodePath in roots:
			var node := get_node_or_null(path)
			if node:
				targets.append(node)
	for target: Node in targets:
		for mesh: MeshInstance3D in target.find_children("*", "MeshInstance3D", true, false):
			_vary(mesh)


func _vary(mesh: MeshInstance3D) -> void:
	if not mesh.mesh:
		return
	var seed := _hash(mesh.global_position)
	for i in mesh.mesh.get_surface_count():
		if mesh.get_surface_override_material(i) != null:
			continue
		var source := mesh.get_active_material(i) as ShaderMaterial
		# Absent on the ash, lantern and cutaway materials, which must stay shared.
		if source == null or source.get_shader_parameter("pulse_rate") == null:
			continue
		var local := source.duplicate() as ShaderMaterial
		mesh.set_surface_override_material(i, local)
		var glow: Color = local.get_shader_parameter("glow_color")
		# h1 leans the tint toward teal or cyan, h2 the tempo, h3 the phase; using
		# separate channels keeps a bright cap from always being a fast one.
		var h1 := _channel(seed, 0)
		var h2 := _channel(seed, 1)
		var h3 := _channel(seed, 2)
		local.set_shader_parameter(
			"glow_color",
			Color.from_hsv(
				fposmod(glow.h + (h1 - 0.5) * 2.0 * hue_swing, 1.0),
				clampf(glow.s + h2 * saturation_lift, 0.0, 1.0),
				clampf(glow.v + (h3 - 0.5) * 2.0 * value_swing, 0.05, 1.0),
				glow.a,
			),
		)
		local.set_shader_parameter("pulse_rate", lerpf(tempo_range.x, tempo_range.y, h2))
		local.set_shader_parameter("pulse_phase", h3 * TAU)
		local.set_shader_parameter(
			"glow_strength",
			clampf(local.get_shader_parameter("glow_strength"), 0.0, 3.0) * lerpf(strength_range.x, strength_range.y, h3),
		)


func _hash(pos: Vector3) -> int:
	var q := Vector3i(roundi(pos.x * 8.0), roundi(pos.y * 8.0), roundi(pos.z * 8.0))
	var n := (absi(q.x) * 73856093) ^ (absi(q.y) * 19349663) ^ (absi(q.z) * 83492791)
	return n & 0x7FFFFFFF


func _channel(seed: int, index: int) -> float:
	var h := (seed * 2654435761 + index * 40503) & 0x7FFFFFFF
	h ^= h >> 15
	h = (h * 2246822519) & 0x7FFFFFFF
	h ^= h >> 13
	return float(h & 0xFFFFF) / 1048575.0
