extends Node

@export var figure: Node3D
@export var occluders: Array[NodePath] = []
@export_range(0.4, 2.0, 0.05) var radius := 0.85
@export_range(0.1, 0.9, 0.05) var softness := 0.45
const CUTAWAY_SHADER := preload("res://terrain/atmosphere/walker_cutaway.gdshader")
var _materials: Array[ShaderMaterial] = []

func _ready() -> void:
	process_priority = 100
	var converted := {}
	for path in occluders:
		# Construction Mode can delete a prop this node still points at.
		var prop := get_node_or_null(path)
		if prop == null:
			continue
		var meshes := prop.find_children("*", "MeshInstance3D", true, false)
		if prop is MeshInstance3D:
			meshes.append(prop)
		for mesh: MeshInstance3D in meshes:
			if mesh.mesh == null:
				continue
			for surface in mesh.mesh.get_surface_count():
				var source := mesh.get_active_material(surface) as StandardMaterial3D
				if source == null:
					continue
				if not converted.has(source):
					var material := ShaderMaterial.new()
					material.shader = CUTAWAY_SHADER
					for property in ["albedo_texture", "metallic_texture", "roughness_texture", "normal_texture", "albedo_color", "metallic", "roughness", "normal_scale"]:
						material.set_shader_parameter(property, source.get(property))
					material.set_shader_parameter("specular", source.metallic_specular)
					material.set_shader_parameter("uv_scale", source.uv1_scale)
					material.set_shader_parameter("uv_offset", source.uv1_offset)
					converted[source] = material
					_materials.append(material)
				mesh.set_surface_override_material(surface, converted[source])
	_process(0.0)

func _process(_delta: float) -> void:
	if figure == null or not is_instance_valid(figure):
		return
	var camera := get_viewport().get_camera_3d()
	var center := figure.global_position + Vector3.UP * 0.9
	var active := camera != null and figure.is_visible_in_tree()
	if active:
		active = not camera.is_position_behind(center)
	for material in _materials:
		material.set_shader_parameter("cutaway_enabled", active)
	if not active:
		return
	var feet := camera.unproject_position(figure.global_position + Vector3.UP * 0.35)
	var head := camera.unproject_position(figure.global_position + Vector3.UP * 1.45)
	var screen_center := camera.unproject_position(center)
	var screen_radius := screen_center.distance_to(camera.unproject_position(center + camera.global_basis.x * radius))
	var depth := -(camera.get_camera_transform().affine_inverse() * center).z
	for material in _materials:
		material.set_shader_parameter("cutaway_feet", feet)
		material.set_shader_parameter("cutaway_head", head)
		material.set_shader_parameter("cutaway_radius", maxf(screen_radius, 1.0))
		material.set_shader_parameter("cutaway_softness", softness)
		material.set_shader_parameter("walker_depth", depth)
		material.set_shader_parameter("cutaway_camera_position", camera.get_camera_transform().origin)
