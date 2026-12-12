extends MeshInstance3D
class_name VaelmoraStonePaver

# A reusable, deterministic low-poly slate step. The path spawner varies its
# dimensions and seed so every placed paver keeps the same style without clones.
var _rng := RandomNumberGenerator.new()

const TOP_PALETTE := [
	Color("#8b9baa"), Color("#7d90a3"), Color("#a0adb9"),
	Color("#788a9d"), Color("#8d9eaf"), Color("#708296")
]
const EDGE_PALETTE := [
	Color("#3f5063"), Color("#35465a"), Color("#48596c")
]

func configure(stone_size: Vector3, seed_value: int, mineral_glint: bool = false) -> void:
	_rng.seed = seed_value
	var half_length := stone_size.x * 0.5
	var half_width := stone_size.z * 0.5
	var height := stone_size.y
	var sides := 8
	var top: Array[Vector3] = []
	var bottom: Array[Vector3] = []
	for i in sides:
		var angle := TAU * float(i) / float(sides)
		var radius_x := _rng.randf_range(0.82, 1.03)
		var radius_z := _rng.randf_range(0.82, 1.03)
		top.append(Vector3(
			cos(angle) * half_length * radius_x,
			height * _rng.randf_range(0.72, 1.02),
			sin(angle) * half_width * radius_z
		))
		bottom.append(Vector3(
			cos(angle) * half_length * radius_x * 0.88,
			-0.12,
			sin(angle) * half_width * radius_z * 0.88
		))

	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var center := Vector3(0.0, height * 0.86, 0.0)
	for i in sides:
		var next := (i + 1) % sides
		var facet: Color = TOP_PALETTE[_rng.randi_range(0, TOP_PALETTE.size() - 1)]
		_triangle(surface, center, top[next], top[i], facet)
		var edge: Color = EDGE_PALETTE[_rng.randi_range(0, EDGE_PALETTE.size() - 1)]
		_triangle(surface, top[i], top[next], bottom[next], edge)
		_triangle(surface, top[i], bottom[next], bottom[i], edge.darkened(0.1))
	surface.generate_normals()
	mesh = surface.commit()

	var slate := StandardMaterial3D.new()
	slate.vertex_color_use_as_albedo = true
	slate.roughness = 0.94
	slate.metallic = 0.0
	material_override = slate
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	if mineral_glint:
		_add_mineral_glint(stone_size)


func _triangle(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, color: Color) -> void:
	surface.set_color(color)
	surface.add_vertex(a)
	surface.set_color(color)
	surface.add_vertex(b)
	surface.set_color(color)
	surface.add_vertex(c)


func _add_mineral_glint(stone_size: Vector3) -> void:
	var glint := MeshInstance3D.new()
	glint.name = "Teal Mineral Glint"
	var shard := SphereMesh.new()
	shard.radial_segments = 5
	shard.rings = 2
	shard.radius = 0.14
	shard.height = 0.075
	glint.mesh = shard
	glint.position = Vector3(
		_rng.randf_range(-stone_size.x * 0.22, stone_size.x * 0.22),
		stone_size.y * 0.93 + 0.012,
		_rng.randf_range(-stone_size.z * 0.22, stone_size.z * 0.22)
	)
	glint.scale = Vector3(1.2, 0.72, 0.72)
	var mineral := StandardMaterial3D.new()
	mineral.albedo_color = Color("#3da3ad")
	mineral.emission_enabled = true
	mineral.emission = Color("#176d7d")
	mineral.emission_energy_multiplier = 0.5
	mineral.roughness = 0.38
	glint.material_override = mineral
	glint.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(glint)
