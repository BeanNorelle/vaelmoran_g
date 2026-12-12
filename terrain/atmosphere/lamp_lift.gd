extends Node

# The darkness pass only ever opened around the player, so every lamp in the
# basin was painted back over by the abyss tint and its pool never reached the
# screen. Hand the fog the real lights - position, reach, hue and output - so a
# lit threshold stays lit and a warm lamp spills warm onto the ground.
#
# Reading the Light3D nodes instead of authoring positions means moving or
# recolouring a lamp needs no second edit, and the per-frame refresh makes each
# lamp's own flicker show up in the fog for free.
#
# Which lamps get a pool is decided once, in _collect, and never again. It used
# to be re-decided every frame: lamps within a radius of the walker were ranked
# by output and only the top eight were kept, so walking carried one lamp across
# that radius and it took another lamp's slot with it. Pools switched on and off
# as you moved, and a lamp you were standing beside could have no pool at all
# because a brighter one off-screen held its slot. There is no ranking now and
# no cap to compete for: every collected lamp keeps the same slot for the whole
# session, so only the lamp's own flicker animates its pool.

const LAMP_LIMIT := 32

@export var fog_path: NodePath = NodePath("../Visibility")
## How much of the darkness a lamp removes inside its reach.
@export_range(0.0, 1.5, 0.01) var lift := 0.88
## How much of the lamp's own hue is painted into the remaining fog.
@export_range(0.0, 2.0, 0.01) var spill := 0.36
## Multiplier on each light's omni_range. Lamps reach further than their lit
## pool, so the default trims the lift to the part that actually reads.
@export_range(0.05, 4.0, 0.05) var reach_scale := 1.0
## A lamp needs energy * range above this to open the fog at all; the faint
## bounce fills only ever flattened the pools of the lamps beside them. Judged
## once from the authored output, not per frame, so a flickering lamp can never
## cross the line and blink, and no lamp can push another one out.
@export_range(0.0, 40.0, 0.05) var minimum_output := 9.6
@export var ignore: Array[NodePath] = []

var _fog: ShaderMaterial
var _candidates: Array[OmniLight3D] = []
var _positions := PackedVector4Array()
var _hues := PackedVector4Array()
var _grounds := PackedFloat32Array()


func _ready() -> void:
	var panel := get_node_or_null(fog_path) as MeshInstance3D
	_fog = panel.material_override if panel != null else null
	if _fog == null:
		set_process(false)
		return
	_positions.resize(LAMP_LIMIT)
	_hues.resize(LAMP_LIMIT)
	_grounds.resize(LAMP_LIMIT)
	_collect.call_deferred()


func _collect() -> void:
	var skip: Array[Node] = []
	for path: NodePath in ignore:
		var node := get_node_or_null(path)
		if node != null:
			skip.append(node)
	_candidates.clear()
	for light in get_tree().current_scene.find_children("*", "OmniLight3D", true, false):
		var omni := light as OmniLight3D
		if omni == null or not omni.visible or skip.has(omni):
			continue
		if not omni.is_inside_tree() or not omni.is_visible_in_tree():
			continue
		# A figure-only rim light has no pool on the ground to lift.
		if omni.light_cull_mask & 1 == 0:
			continue
		if omni.light_energy * omni.omni_range < minimum_output:
			continue
		_candidates.append(omni)


func _process(_delta: float) -> void:
	if _candidates.is_empty():
		_collect.call_deferred()
		return
	for i in LAMP_LIMIT:
		if i >= _candidates.size():
			_positions[i] = Vector4.ZERO
			_hues[i] = Vector4.ZERO
			_grounds[i] = 0.0
			continue
		var lamp := _candidates[i]
		if not is_instance_valid(lamp):
			_candidates.clear()
			_collect.call_deferred()
			return
		var at := lamp.global_position
		# A light switched off at runtime must stop lifting the fog. It keeps its
		# slot at zero output so nothing else moves when it comes back on.
		var output := lamp.light_energy if lamp.visible and lamp.is_visible_in_tree() else 0.0
		_positions[i] = Vector4(at.x, at.y, at.z, maxf(0.0, lamp.omni_range * reach_scale))
		var color := lamp.light_color
		# A lamp's real light and its fog pool are art-directed separately: these
		# two metas scale or ground the murk only, so quieting a bloom never dims
		# the caps the same lamp is lit to hold up.
		var weight := float(lamp.get_meta("fog_weight")) if lamp.has_meta("fog_weight") else 1.0
		_hues[i] = Vector4(color.r, color.g, color.b, clampf(output * 0.5 * weight, 0.0, 1.0))
		_grounds[i] = 1.0 if lamp.has_meta("fog_ground") else 0.0
	_fog.set_shader_parameter("lamp_positions", _positions)
	_fog.set_shader_parameter("lamp_hues", _hues)
	_fog.set_shader_parameter("lamp_ground", _grounds)
	_fog.set_shader_parameter("lamp_lift", lift)
	_fog.set_shader_parameter("lamp_spill", spill)
