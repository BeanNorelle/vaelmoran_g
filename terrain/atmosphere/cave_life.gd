extends Node

const Highlight := preload("res://terrain/atmosphere/prop_highlight.gd")
const Bake := preload("res://terrain/atmosphere/bake_ground_light.gd")
const LAMP_UNIFORMS := [&"cave_blue_lamp_a", &"cave_blue_lamp_b"]
@export var baked_ground: Image
@onready var level := get_parent()
@onready var walker = level.get_node("Spore Field/Walker")

func _ready() -> void:
	for node: Node3D in level.find_children("*", "Node3D", true, false):
		Highlight.apply(node)
	get_tree().node_added.connect(_placed_prop)
	# The last spill markers enter the tree after this controller.
	level.get_node("Spore Field").terrain_refreshed.connect(_bake_ground)
	call_deferred("_bake_ground")

func _bake_ground() -> void:
	var ground = level.get_node("Spore Field")
	var markers := get_tree().get_nodes_in_group(&"baked_mushroom_spill")
	var key := Bake.signature(ground.field, markers)
	var light_image := baked_ground
	if light_image == null or light_image.get_meta("bake_key", "") != key:
		light_image = Bake.from_markers(ground.field, markers)
	var atlas := ImageTexture.create_from_image(light_image)
	level.get_node("Terrain3D").material.set_shader_param("cave_spill", atlas)
	ground.clean_material.set_shader_parameter("cave_spill", atlas)
	for chunk in ground.chunks.values():
		chunk.material_override.set_shader_parameter("cave_spill", atlas)

func _placed_prop(node: Node) -> void:
	if node is Node3D and node.get_parent() != null and node.get_parent().name == &"Construction Props" and level.is_ancestor_of(node):
		Highlight.apply(node)

func _process(_delta: float) -> void:
	var center: Vector3 = walker.global_position + Vector3.UP
	RenderingServer.global_shader_parameter_set(&"cave_walker", Vector4(center.x, center.y, center.z, walker.lantern_radius))
	var lamps := get_tree().get_nodes_in_group(&"blue_refuge")
	for i in LAMP_UNIFORMS.size():
		var source := Vector4.ZERO
		if i < lamps.size():
			var lamp := lamps[i] as OmniLight3D
			var color := lamp.light_color
			if lamp.is_visible_in_tree() and lamp.light_energy > 0.01 and color.b > color.g and color.b > color.r:
				var pos := lamp.global_position
				source = Vector4(pos.x, pos.y, pos.z, lamp.omni_range)
		RenderingServer.global_shader_parameter_set(LAMP_UNIFORMS[i], source)

func _exit_tree() -> void:
	RenderingServer.global_shader_parameter_set(&"cave_walker", Vector4(0, 0, 0, -1))
	for key in LAMP_UNIFORMS:
		RenderingServer.global_shader_parameter_set(key, Vector4.ZERO)
