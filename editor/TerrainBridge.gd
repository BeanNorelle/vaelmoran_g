extends RefCounted
class_name VaelmoraTerrainBridge

# All world queries Construction Mode needs: screen picking, terrain height,
# slope, snapping and keep-out. Terrain3D is queried through its runtime data so
# this works in a normal game build, not only inside the editor.
const MARCH_STEP := 1.5
const MARCH_LIMIT := 900.0

var level: Node
var terrain: Terrain3D
var field: Node
var space: PhysicsDirectSpaceState3D
var pick_mask := 0xFFFFFFFF
var exclude: Array[RID] = []
var occupied: Callable
var keepout_lookup: Callable


func bind(node: Node) -> bool:
	level = node
	var root := node.get_tree().root
	space = root.get_world_3d().direct_space_state
	terrain = node.get_node_or_null("Terrain3D") as Terrain3D
	field = node.get_node_or_null("Spore Field")
	return terrain != null


func has_terrain() -> bool:
	return terrain != null and terrain.data != null


func height_at(point: Vector3) -> float:
	if has_terrain():
		var value: float = terrain.data.get_surface_height(point)
		if is_finite(value):
			return value
	if field:
		return field.sample(point).r
	return point.y


func normal_at(point: Vector3) -> Vector3:
	var sample := Vector3(point.x, height_at(point), point.z)
	if has_terrain():
		var value: Vector3 = terrain.data.get_normal(sample)
		if is_finite(value.x) and is_finite(value.y) and is_finite(value.z) and absf(value.length_squared() - 1.0) < 0.02:
			return value
	# A 1 m finite difference is enough for slope tests and matches the
	# vertex spacing scale the basin is authored at.
	var east := Vector3(sample.x + 1.0, height_at(sample + Vector3(1, 0, 0)), sample.z)
	var north := Vector3(sample.x, height_at(sample + Vector3(0, 0, 1)), sample.z + 1.0)
	var derived := (north - sample).cross(east - sample).normalized()
	return derived if derived.length_squared() > 0.9 else Vector3.UP


func slope_degrees_at(point: Vector3) -> float:
	return rad_to_deg(Vector3.UP.angle_to(normal_at(point)))


func aligned_transform(point: Vector3, yaw: float, align: bool) -> Transform3D:
	var origin := Vector3(point.x, height_at(point), point.z)
	var up := normal_at(point) if align else Vector3.UP
	if up.length_squared() < 0.9:
		up = Vector3.UP
	up = up.normalized()
	# The asset's own forward axis is kept rather than re-derived from the
	# surface, so yaw handles stay intuitive on steep ground.
	var forward: Vector3 = Basis.from_euler(Vector3(0, yaw, 0)) * Vector3(0, 0, -1)
	forward = forward - up * forward.dot(up)
	if forward.length_squared() < 0.0001:
		forward = Vector3(0, 0, -1)
	forward = forward.normalized()
	return Transform3D(Basis(forward.cross(up).normalized(), up, -forward), origin)


func snap(point: Vector3, step: float) -> Vector3:
	if step <= 0.0:
		return point
	return Vector3(roundf(point.x / step) * step, point.y, roundf(point.z / step) * step)


func jittered_snap(point: Vector3, step: float, amount: float, source: RandomNumberGenerator) -> Vector3:
	if step <= 0.0:
		return point
	var base := snap(point, step)
	var reach := step * clampf(amount, 0.0, 1.0) * 0.5
	return base + Vector3(source.randf_range(-reach, reach), 0.0, source.randf_range(-reach, reach))


func pick(screen: Vector2, camera: Camera3D, reach: float = 600.0) -> Dictionary:
	var result := {"point": Vector3.INF, "node": null, "uid": "", "distance": INF, "source": "miss"}
	if camera == null or space == null:
		return result
	var from := camera.project_ray_origin(screen)
	var direction := camera.project_ray_normal(screen)
	var query := PhysicsRayQueryParameters3D.create(from, from + direction * reach, pick_mask, exclude)
	query.collide_with_areas = false
	var hit := space.intersect_ray(query)
	if not hit.is_empty():
		var collider: Node = hit.get("collider")
		var point: Vector3 = hit.get("position")
		result["point"] = Vector3(point.x, height_at(point), point.z)
		result["node"] = collider
		result["distance"] = from.distance_to(point)
		result["source"] = "physics"
		result["uid"] = uid_of(collider)
	else:
		var marched := march(from, direction, reach)
		if marched.is_finite():
			result["point"] = marched
			result["source"] = "march"
			result["distance"] = from.distance_to(marched)
	if result["point"] != Vector3.INF:
		result["normal"] = normal_at(result["point"])
		result["slope"] = rad_to_deg(Vector3.UP.angle_to(result["normal"]))
	return result


func march(from: Vector3, direction: Vector3, reach: float) -> Vector3:
	# Safety net for picking where collision is disabled or the ray leaves the
	# authored region; finds the first sample that drops below the surface.
	var steps := int(minf(reach, MARCH_LIMIT) / MARCH_STEP)
	var previous := from
	for i in range(1, steps + 1):
		var current := from + direction * (MARCH_STEP * float(i))
		if current.y <= height_at(current):
			var low := current - direction * MARCH_STEP
			var high := current
			for bisection in 12:
				var middle := (low + high) * 0.5
				if middle.y <= height_at(middle):
					high = middle
				else:
					low = middle
			var found := (low + high) * 0.5
			return Vector3(found.x, height_at(found), found.z)
	return Vector3.INF


func on_terrain(point: Vector3) -> bool:
	if not has_terrain():
		return false
	return terrain.data.has_regionp(point)


func extents() -> Rect2:
	if not has_terrain():
		return Rect2(-60, -60, 120, 120)
	var reach := float(terrain.region_size) * terrain.vertex_spacing
	var regions: Array = terrain.data.get_regions_all().keys()
	if regions.is_empty():
		return Rect2(-60, -60, 120, 120)
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for location in regions:
		var corner := Vector2(location.x, location.y) * reach
		lo = Vector2(minf(lo.x, corner.x), minf(lo.y, corner.y))
		hi = Vector2(maxf(hi.x, corner.x + reach), maxf(hi.y, corner.y + reach))
	return Rect2(-60, -60, 120, 120) if not (lo.is_finite() and hi.is_finite()) else Rect2(lo, hi - lo)


func region_of(point: Vector3) -> Vector2i:
	if not has_terrain():
		return Vector2i.ZERO
	return terrain.data.get_region_location(point)


func texel_of(point: Vector3) -> Vector2i:
	if not has_terrain():
		return Vector2i.ZERO
	return terrain.data.world_to_vgrid(point)


func spacing_clear(point: Vector3, radius: float, ignore_uid: String = "") -> bool:
	if occupied.is_valid():
		return occupied.call(point, radius, ignore_uid)
	return true


func keepout_reason(point: Vector3, margin: float = 0.0) -> String:
	if keepout_lookup.is_valid():
		return keepout_lookup.call(point, margin)
	return ""


func uid_of(node: Node) -> String:
	var probe := node
	while probe != null:
		if probe.has_meta("dev_uid"):
			return String(probe.get_meta("dev_uid"))
		probe = probe.get_parent()
	return ""
