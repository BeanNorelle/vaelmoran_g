extends Node

# Every mote in the basin is an arm's-length speck, so nothing sits between the
# lens and the floor and the frame has no near field. A few large, dim, slow
# clouds crossing in front of the camera read as spore density in the air
# rather than as more dust on the ground.

@export var camera: NodePath
## Slide the cloud toward the lens so it lands in the lower band of the frame.
@export var toward_lens := 5.4
@export var below_lens := -1.1
## Off for the beds parked against a landmark, which should stay where they are.
@export var follow_camera := true
@export_range(1, 40, 1) var count := 18
@export_range(0.05, 3.0, 0.05) var mote_size := 1.7
@export_range(1.0, 60.0, 0.5) var lifetime := 22.0
@export var extents := Vector3(7.5, 3.0, 7.5)
@export var tint := Color(0.5, 0.74, 0.82)
@export_range(0.0, 2.0, 0.01) var brightness := 0.55

var _cloud: CPUParticles3D
var _view: Camera3D


func _ready() -> void:
	_view = get_node_or_null(camera) as Camera3D
	var quad := QuadMesh.new()
	quad.size = Vector2(mote_size, mote_size)
	var soft := ShaderMaterial.new()
	soft.shader = load("res://spores/mote_soft.gdshader")
	soft.set_shader_parameter("mote_tint", tint * brightness)
	soft.set_shader_parameter("softness", 0.42)
	# Ahead of the darkness pass: these sit between the lens and the fog, so
	# fogging them back down is what made the near field read as empty.
	soft.render_priority = 127
	quad.material = soft
	_cloud = CPUParticles3D.new()
	_cloud.mesh = quad
	_cloud.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_cloud.amount = count
	_cloud.lifetime = lifetime
	# Start mid-cycle so the first frame already has motes crossing the frame.
	_cloud.preprocess = lifetime * 0.6
	_cloud.local_coords = false
	_cloud.direction = Vector3(0.18, 1.0, -0.12)
	_cloud.spread = 46.0
	_cloud.gravity = Vector3(0.0, 0.045, 0.0)
	_cloud.initial_velocity_min = 0.02
	_cloud.initial_velocity_max = 0.09
	_cloud.angle_min = 20.0
	_cloud.angle_max = 70.0
	_cloud.scale_amount_min = 0.55
	_cloud.scale_amount_max = 1.6
	_cloud.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_cloud.emission_box_extents = extents
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.18, 0.72, 1.0])
	fade.colors = PackedColorArray([Color.TRANSPARENT, Color(1, 1, 1, 0.8), Color(1, 1, 1, 0.55), Color.TRANSPARENT])
	_cloud.color_ramp = fade
	add_child(_cloud)


func _process(_delta: float) -> void:
	if _view == null or not _view.is_inside_tree():
		_view = get_viewport().get_camera_3d() as Camera3D
	if not follow_camera or _view == null:
		return
	# basis.z points back from the view direction, so sliding along it moves a
	# point down the frame under the isometric camera.
	_cloud.global_position = _view.global_position + _view.global_transform.basis.z * toward_lens \
		+ Vector3(0, below_lens, 0)
