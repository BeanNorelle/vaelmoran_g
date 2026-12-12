@tool
extends Node

# The ambient motes ride along with the player, so the mushroom beds themselves
# sit in dead air. Give each cluster its own rising cloud, tinted to that
# cluster's light so the spores read as lit by the caps instead of painted white.

@export var anchors: Array[NodePath] = []
@export var tints: Array[Color] = []
@export_range(1, 60, 1) var count := 22
@export_range(0.2, 4.0, 0.05) var radius := 1.15
@export_range(0.0, 3.0, 0.05) var lift := 0.6
@export_range(0.0, 1.0, 0.01) var brightness := 0.85


func _ready() -> void:
	for i in anchors.size():
		var anchor := get_node_or_null(anchors[i]) as Node3D
		if anchor == null:
			continue
		var quad := QuadMesh.new()
		quad.size = Vector2(0.115, 0.115)
		var mote := ShaderMaterial.new()
		mote.shader = preload("res://spores/mote.gdshader")
		var tint: Color = tints[i] if i < tints.size() else Color(0.64, 0.76, 0.78)
		mote.set_shader_parameter("mote_tint", tint * brightness)
		quad.material = mote
		var cloud := CPUParticles3D.new()
		cloud.mesh = quad
		cloud.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cloud.amount = count
		cloud.lifetime = 6.5
		# Pre-roll so the first visible frame already has spores in the air.
		cloud.preprocess = 4.0
		cloud.local_coords = false
		cloud.direction = Vector3.UP
		cloud.spread = 58.0
		cloud.gravity = Vector3(0.03, 0.1, 0.0)
		cloud.initial_velocity_min = 0.03
		cloud.initial_velocity_max = 0.15
		cloud.scale_amount_min = 0.3
		cloud.scale_amount_max = 1.0
		cloud.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		cloud.emission_box_extents = Vector3(radius, radius * 0.55, radius)
		var fade := Gradient.new()
		fade.offsets = PackedFloat32Array([0.0, 0.2, 0.64, 1.0])
		fade.colors = PackedColorArray([Color.TRANSPARENT, Color(1, 1, 1, 0.72), Color(1, 1, 1, 0.48), Color.TRANSPARENT])
		cloud.color_ramp = fade
		add_child(cloud)
		cloud.global_position = anchor.global_position + Vector3(0, lift, 0)
