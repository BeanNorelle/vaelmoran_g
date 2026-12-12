extends Node

@export var props: Array[NodePath] = []
@export_range(0.1, 1.0, 0.05) var lod_bias := 0.5

func _ready() -> void:
	for path in props:
		# Construction Mode can delete a prop this node still points at.
		var prop := get_node_or_null(path)
		if prop == null:
			continue
		var meshes := prop.find_children("*", "MeshInstance3D", true, false)
		if prop is MeshInstance3D:
			meshes.append(prop)
		for mesh: MeshInstance3D in meshes:
			if mesh.mesh is ArrayMesh:
				mesh.lod_bias = lod_bias

# The outermost "Lantern Light" is a zero-energy carrier that only exists to
# position its children, so pulse every descendant that actually carries energy.
@onready var entrance_lights: Array[OmniLight3D] = []
var entrance_energy: Array[float] = []
var lamp_time := 0.0

func _init_entrance() -> void:
	var root := get_node_or_null("../carapace_dwelling_02/Entrance Lantern")
	if root == null:
		return
	for light in root.find_children("*", "OmniLight3D", true, false):
		if light.light_energy <= 0.01:
			continue
		entrance_lights.append(light)
		entrance_energy.append(light.light_energy)

func _process(delta: float) -> void:
	if entrance_lights.is_empty():
		_init_entrance()
		if entrance_lights.is_empty():
			return
	lamp_time += delta
	var breath := 1.0 + 0.055 * sin(lamp_time * 2.3) + 0.028 * sin(lamp_time * 4.7)
	for i in entrance_lights.size():
		entrance_lights[i].light_energy = entrance_energy[i] * breath
