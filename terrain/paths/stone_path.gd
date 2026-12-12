extends Node3D
class_name VaelmoraStonePath

# Builds a winding, walkable-looking run of individual pavers over the live
# Terrain3D surface. The terrain already supplies collision, so stones stay art
# props and do not create small collider lips under the player's feet.
const PAVER_SCENE := preload("res://terrain/paths/stone_paver.tscn")

@export var route_points := PackedVector3Array()
@export_range(0.8, 2.0, 0.05) var stone_spacing := 1.24
@export_range(0.0, 0.25, 0.01) var lateral_jitter := 0.09
@export var path_seed := 20261205

var _built := false
var _rng := RandomNumberGenerator.new()
var _terrain: Terrain3D


func _ready() -> void:
	_build_path.call_deferred()


func _build_path() -> void:
	if _built or route_points.size() < 2:
		return
	var level := get_parent()
	_terrain = level.get_node_or_null("Terrain3D") as Terrain3D
	if _terrain == null:
		push_warning("Stone Path: Terrain3D node was not found; path was not built.")
		return
	var wait_frames := 0
	while _terrain.data == null and wait_frames < 120:
		await get_tree().process_frame
		wait_frames += 1
	if _terrain.data == null:
		push_warning("Stone Path: Terrain3D data did not become ready; path was not built.")
		return
	_built = true
	_rng.seed = path_seed
	var samples := _sample_route()
	for index in samples.size():
		var point: Vector3 = samples[index]
		var before: Vector3 = samples[maxi(0, index - 1)]
		var after: Vector3 = samples[mini(samples.size() - 1, index + 1)]
		var forward := Vector2(after.x - before.x, after.z - before.z)
		if forward.length_squared() < 0.0001:
			continue
		forward = forward.normalized()
		var across := Vector2(-forward.y, forward.x)
		var offset := across * _rng.randf_range(-lateral_jitter, lateral_jitter)
		point.x += offset.x
		point.z += offset.y
		point.y = _height_at(point) + 0.035
		var normal := _normal_at(point)
		var axis_x := Vector3(forward.x, 0.0, forward.y)
		axis_x = (axis_x - normal * axis_x.dot(normal)).normalized()
		var axis_z := axis_x.cross(normal).normalized()
		if axis_x.length_squared() < 0.8 or axis_z.length_squared() < 0.8:
			axis_x = Vector3(forward.x, 0.0, forward.y).normalized()
			normal = Vector3.UP
			axis_z = axis_x.cross(normal).normalized()
		var paver := PAVER_SCENE.instantiate() as Node3D
		paver.name = "Slate Step %02d" % (index + 1)
		add_child(paver)
		var length := stone_spacing * _rng.randf_range(0.96, 1.18)
		var width := _rng.randf_range(0.82, 1.10)
		paver.call("configure", Vector3(length, _rng.randf_range(0.20, 0.28), width), _rng.randi(), index % 8 == 3)
		var basis := Basis(axis_x, normal, axis_z)
		paver.transform = Transform3D(basis, to_local(point))


func _sample_route() -> Array[Vector3]:
	var samples: Array[Vector3] = []
	for segment in range(route_points.size() - 1):
		var p1 := route_points[segment]
		var p2 := route_points[segment + 1]
		var p0 := route_points[maxi(0, segment - 1)]
		var p3 := route_points[mini(route_points.size() - 1, segment + 2)]
		var span := Vector2(p2.x - p1.x, p2.z - p1.z).length()
		var divisions := maxi(2, int(ceil(span / stone_spacing)))
		for step in divisions:
			samples.append(_catmull_rom(p0, p1, p2, p3, float(step) / float(divisions)))
	samples.append(route_points[route_points.size() - 1])
	return samples


func _catmull_rom(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: float) -> Vector3:
	var t2 := t * t
	var t3 := t2 * t
	return Vector3(
		0.5 * ((2.0 * p1.x) + (-p0.x + p2.x) * t + (2.0 * p0.x - 5.0 * p1.x + 4.0 * p2.x - p3.x) * t2 + (-p0.x + 3.0 * p1.x - 3.0 * p2.x + p3.x) * t3),
		0.0,
		0.5 * ((2.0 * p1.z) + (-p0.z + p2.z) * t + (2.0 * p0.z - 5.0 * p1.z + 4.0 * p2.z - p3.z) * t2 + (-p0.z + 3.0 * p1.z - 3.0 * p2.z + p3.z) * t3)
	)


func _height_at(point: Vector3) -> float:
	if _terrain != null and _terrain.data != null:
		var height: float = _terrain.data.get_surface_height(point)
		if is_finite(height):
			return height
	return point.y


func _normal_at(point: Vector3) -> Vector3:
	if _terrain != null and _terrain.data != null:
		var value: Vector3 = _terrain.data.get_normal(Vector3(point.x, _height_at(point), point.z))
		if is_finite(value.x) and is_finite(value.y) and is_finite(value.z) and value.length_squared() > 0.8:
			return value.normalized()
	return Vector3.UP
