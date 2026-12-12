@tool
extends Node3D

# The bulb overlay stays visible through the dwelling fog.

@export var glow_color := Color(1.0, 0.55, 0.16)
@export_range(0.0, 3.0, 0.01) var glow_energy := 1.0
@export_range(0.1, 4.0, 0.05) var pulse_rate := 1.15
@export_range(0.0, 1.0, 0.01) var pulse_depth := 0.025
@export var light: NodePath

var _glow: ShaderMaterial
var _ember: OmniLight3D
var _ember_energy := 0.0
var _time := 0.0


func _ready() -> void:
	_glow = ShaderMaterial.new()
	_glow.shader = preload("res://terrain/mushrooms/entrance_lamp_glow.gdshader")
	_glow.set_shader_parameter("pigment", preload("res://terrain/mushrooms/lampost_02_512_lampost_02_basecolor.jpg"))
	_glow.set_shader_parameter("glow_color", glow_color)
	_glow.set_shader_parameter("glow_energy", glow_energy)
	# Draw over the cavern darkness pass (126), with normal scene depth testing.
	_glow.render_priority = 127
	var meshes := find_children("*", "MeshInstance3D", true, false)
	if is_class("MeshInstance3D"):
		meshes.append(self)
	for mesh: MeshInstance3D in meshes:
		mesh.material_overlay = _glow
	_ember = get_node_or_null(light) as OmniLight3D
	if _ember:
		_ember_energy = _ember.light_energy


func _process(delta: float) -> void:
	# The editor persists whatever _process last wrote, so pulsing in the
	# viewport would ratchet light_energy away from its authored value.
	if Engine.is_editor_hint() or _glow == null:
		return
	_time += delta
	# A slow swell plus a faster flutter keeps the ember from reading as a loop.
	var breath := 0.62 * sin(_time * pulse_rate) + 0.38 * sin(_time * pulse_rate * 2.7 + 1.3)
	_glow.set_shader_parameter("pulse", 1.0 + pulse_depth * breath)
	_glow.set_shader_parameter("glow_energy", glow_energy)
	if _ember:
		_ember.light_energy = _ember_energy * (1.0 + pulse_depth * 0.7 * breath)
