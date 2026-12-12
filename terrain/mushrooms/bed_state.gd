@tool
extends Node3D

enum Growth { EMPTY, GROWING, READY }

# Dormant beds were nearly unlit and every state shared the cave's own teal, so
# a croppable bed looked like bare rock. Three hues that run slate -> cyan ->
# bright cyan, far enough apart to read at a glance, and bright enough to
# survive the darkness pass. Even the dormant state carries a faint glow: at the
# old energy a bed was the darkest ring in the frame and read as scenery.
const STATE_EMISSION := [Color(0.24, 0.42, 0.62), Color(0.16, 0.58, 0.72), Color(0.28, 0.86, 0.96)]
const STATE_ENERGY := [0.5, 0.95, 2.1]
const STATE_GLOW := [0.38, 0.9, 1.9]

@export var growth_state: Growth = Growth.GROWING:
	set(value):
		growth_state = value
		if is_node_ready():
			_update_glow()

var materials: Array[Material] = []
var _breathing := false
var _time := 0.0

func _ready() -> void:
	var meshes := find_children("*", "MeshInstance3D", true, false)
	if is_class("MeshInstance3D"):
		meshes.append(self)
	for mesh: MeshInstance3D in meshes:
		if not mesh.mesh:
			continue
		for i in mesh.mesh.get_surface_count():
			var source := mesh.get_active_material(i)
			if not (source is StandardMaterial3D or source is ShaderMaterial):
				continue
			var local := source.duplicate() as Material
			mesh.set_surface_override_material(i, local)
			materials.append(local)
	_update_glow()

func _process(delta: float) -> void:
	# A bed that only glows when the level is played: writing these in the editor
	# would persist whatever the pulse last happened to be on.
	if Engine.is_editor_hint() or not _breathing:
		return
	_time += delta
	var swell := 1.0 + 0.16 * sin(_time * 1.15 + float(growth_state) * 2.1)
	for mat in materials:
		if mat is StandardMaterial3D:
			mat.emission_energy_multiplier = STATE_ENERGY[growth_state] * swell
		elif mat is ShaderMaterial:
			mat.set_shader_parameter("glow_strength", STATE_GLOW[growth_state] * swell)

func _update_glow() -> void:
	_breathing = growth_state != Growth.EMPTY
	for mat in materials:
		if mat is ShaderMaterial:
			mat.set_shader_parameter("glow_strength", STATE_GLOW[growth_state])
			mat.set_shader_parameter("glow_color", STATE_EMISSION[growth_state])
			# The shoulder band drew a hard outline around every cap while the
			# cap itself stayed dark, and nothing else in the scene is lit that
			# way. The soil carries the state instead.
			mat.set_shader_parameter("edge_boost", 0.0)
		elif mat is StandardMaterial3D:
			# A dead bed keeps a cold slate cast so it still reads as planted
			# ground rather than as another rock.
			mat.albedo_color = STATE_EMISSION[growth_state].lerp(Color(0.55, 0.62, 0.66), 0.45)
			mat.emission_enabled = true
			mat.emission = STATE_EMISSION[growth_state]
			mat.emission_texture = mat.albedo_texture
			mat.emission_energy_multiplier = STATE_ENERGY[growth_state]
