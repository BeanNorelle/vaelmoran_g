extends Node3D

# A coal and its halo are a still image of a fire. Sparks that climb, cool and
# die, and a thin wisp that leaves the top of the flame, are what make the
# threshold read as burning rather than as a painted lamp.

@export_range(1, 60, 1) var ember_count := 18
@export_range(0.5, 8.0, 0.1) var ember_lifetime := 2.4
@export var ember_tint := Color(1.0, 0.6, 0.2)
@export_range(1, 30, 1) var smoke_count := 5
@export_range(1.0, 12.0, 0.1) var smoke_lifetime := 4.2
## Smoke against a cave this dark only reads if it is lit, not if it is a dark
## shape: a near-black wisp over a near-black shell is nothing at all. This tint
## is the grey of a plume catching the fire from below, kept faint so it never
## becomes another soft blob in front of the threshold.
@export var smoke_tint := Color(0.4, 0.33, 0.29)


func _ready() -> void:
	add_child(_build_embers())
	add_child(_build_smoke())


func _quad(size: float, shader_path: String, parameter: String, color: Color) -> QuadMesh:
	var quad := QuadMesh.new()
	quad.size = Vector2(size, size)
	var mat := ShaderMaterial.new()
	mat.shader = load(shader_path)
	mat.set_shader_parameter(parameter, color)
	# Over the darkness pass (126), with depth testing still on: a spark behind
	# the doorway arch has to stay hidden.
	mat.render_priority = 127
	quad.material = mat
	return quad


func _build_embers() -> CPUParticles3D:
	var sparks := CPUParticles3D.new()
	sparks.mesh = _quad(0.2, "res://spores/mote_soft.gdshader", "mote_tint", ember_tint)
	sparks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sparks.amount = ember_count
	sparks.lifetime = ember_lifetime
	sparks.preprocess = ember_lifetime
	sparks.local_coords = false
	sparks.direction = Vector3(0.0, 1.0, 0.0)
	sparks.spread = 26.0
	sparks.gravity = Vector3(0.0, 0.3, 0.0)
	sparks.initial_velocity_min = 0.4
	sparks.initial_velocity_max = 1.1
	sparks.scale_amount_min = 0.3
	sparks.scale_amount_max = 1.0
	sparks.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	sparks.emission_sphere_radius = 0.2
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.1, 0.6, 1.0])
	fade.colors = PackedColorArray([
		Color(1, 1, 1, 0), Color(1, 1, 1, 1), Color(1, 0.75, 0.45, 0.6), Color(1, 0.45, 0.2, 0)])
	sparks.color_ramp = fade
	return sparks


func _build_smoke() -> CPUParticles3D:
	var smoke := CPUParticles3D.new()
	smoke.mesh = _quad(0.9, "res://terrain/mushrooms/smoke_wisp.gdshader", "smoke_tint", smoke_tint)
	smoke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	smoke.amount = smoke_count
	smoke.lifetime = smoke_lifetime
	smoke.preprocess = smoke_lifetime
	smoke.local_coords = false
	# Leaning out over the threshold instead of rising in a column from the
	# middle of the flame: a plume straight up only smears the focal element it
	# is meant to frame, and off to the side it crosses the lit interior, where
	# a grey puff has something bright enough behind it to be seen against.
	smoke.direction = Vector3(0.15, 1.0, 0.55)
	smoke.spread = 18.0
	smoke.gravity = Vector3(0.0, 0.1, 0.0)
	smoke.initial_velocity_min = 0.35
	smoke.initial_velocity_max = 0.62
	# The wisp leaves the top of the lick, not the coal it was born in.
	smoke.position = Vector3(0.0, 0.34, 0.0)
	# Small and thin, or five overlapping gaussian puffs fuse into one soft
	# white blob sitting in front of the doorway: the shape the frame already
	# has too little of, and the reason a plume is usually read as haze.
	smoke.scale_amount_min = 0.28
	smoke.scale_amount_max = 0.62
	smoke.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	smoke.emission_sphere_radius = 0.12
	# The default box is the size of the emitter, so a wisp that climbs out of it
	# is culled before it has faded and the plume looks chopped off at the flame.
	smoke.visibility_aabb = AABB(Vector3(-1.6, -0.6, -1.6), Vector3(3.2, 6.0, 3.2))
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.25, 0.65, 1.0])
	fade.colors = PackedColorArray([
		Color(1, 1, 1, 0), Color(1, 1, 1, 0.34), Color(1, 1, 1, 0.19), Color(1, 1, 1, 0)])
	smoke.color_ramp = fade
	return smoke
