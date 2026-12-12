extends RefCounted
class_name VaelmoraPropFactory

# Owns the runtime prop container, the uid to node registry and a uniform grid
# used for spacing queries. Scene props placed by hand in basin_sculpt.tscn are
# adopted rather than duplicated, so the level keeps its own authored content.
const CONTAINER := "Construction Props"
const GROUP := &"vaelmora_prop"
const CELL := 4.0
const NAME_ATTEMPTS := 256

var level: Node
var bridge: VaelmoraTerrainBridge
var container: Node3D
var nodes: Dictionary = {}
var records: Dictionary = {}
var grid: Dictionary = {}
var scene_cache: Dictionary = {}
var bounds_cache: Dictionary = {}
var navigation_ready := false


func bind(node: Node, terrain_bridge: VaelmoraTerrainBridge) -> void:
	level = node
	bridge = terrain_bridge
	container = node.get_node_or_null(NodePath(CONTAINER)) as Node3D
	if container == null:
		container = Node3D.new()
		container.name = CONTAINER
		node.add_child(container)
	# A single probe tells us whether navigation runtime exists at all; when it
	# does not, obstacle registration stays inert instead of erroring.
	navigation_ready = not node.find_children("*", "NavigationRegion3D", true, false).is_empty()


func scene(path: String) -> PackedScene:
	if scene_cache.has(path):
		return scene_cache[path]
	var resource: PackedScene = null
	if ResourceLoader.exists(path):
		resource = ResourceLoader.load(path, "PackedScene", ResourceLoader.CACHE_MODE_REUSE)
	scene_cache[path] = resource
	return resource


func bounds_of(path: String) -> AABB:
	if bounds_cache.has(path):
		return bounds_cache[path]
	var packed := scene(path)
	var combined := AABB(Vector3(-0.5, -0.5, -0.5), Vector3.ONE)
	if packed != null:
		var root: Node = packed.instantiate()
		var gathered := _gather_bounds(root, Transform3D.IDENTITY)
		if gathered.has_volume():
			combined = gathered
		root.free()
	bounds_cache[path] = combined
	return combined


func _gather_bounds(node: Node, parent_transform: Transform3D) -> AABB:
	# Measured by composing transforms by hand so nothing is ever inserted into
	# the live tree, and physics cannot see a preview instance.
	var local := parent_transform
	if node is Node3D:
		local = local * (node as Node3D).transform
	var combined := AABB()
	var instance := node as MeshInstance3D
	if instance and instance.mesh:
		combined = local * instance.mesh.get_aabb()
	for child in node.get_children():
		var below := _gather_bounds(child, local)
		combined = below if not combined.has_volume() else combined.merge(below)
	return combined


func spawn(record: VaelmoraPropRecord) -> Node3D:
	var packed := scene(record.scene_path)
	if packed == null:
		push_warning("Construction Mode could not load %s" % record.scene_path)
		return null
	var node := packed.instantiate() as Node3D
	if node == null:
		return null
	node.name = _unique_name(record.display_name(), record.uid)
	container.add_child(node)
	node.global_transform = record.transform
	tag(node, record.uid)
	if not record.properties.is_empty():
		record.apply_property(node)
	register(record.uid, node, record)
	return node


func adopt(record: VaelmoraPropRecord) -> Node3D:
	var node := level.get_node_or_null(record.node_path) as Node3D
	if node == null:
		return null
	tag(node, record.uid)
	register(record.uid, node, record)
	return node


func tag(node: Node, uid: String) -> void:
	node.set_meta("dev_uid", uid)
	node.add_to_group(GROUP)
	for body in node.find_children("*", "StaticBody3D", true, false):
		body.set_meta("dev_uid", uid)
		body.add_to_group(GROUP)


func release(uid: String) -> void:
	var node: Node3D = nodes.get(uid)
	if node and is_instance_valid(node):
		node.set_meta("dev_uid", "")
		node.remove_from_group(GROUP)
		node.queue_free()
	deregister(uid)


func restore(uid: String) -> void:
	var record: VaelmoraPropRecord = records.get(uid)
	if record == null or nodes.has(uid):
		return
	var node := adopt(record) if record.origin == VaelmoraPropRecord.Origin.SCENE else null
	if node == null and not record.scene_path.is_empty():
		node = spawn(record)


func register(uid: String, node: Node3D, record: VaelmoraPropRecord) -> void:
	nodes[uid] = node
	records[uid] = record
	_grid_insert(uid, node.global_position if node else Vector3.ZERO)


func deregister(uid: String) -> void:
	nodes.erase(uid)
	records.erase(uid)
	_grid_erase(uid)


func apply_transform(uid: String, transform: Transform3D) -> void:
	var node: Node3D = nodes.get(uid)
	var record: VaelmoraPropRecord = records.get(uid)
	if node and is_instance_valid(node):
		node.global_transform = transform
		_grid_move(uid, node.global_position)
		if record:
			record.transform = node.global_transform
	elif record:
		record.transform = transform


func node_for(uid: String) -> Node3D:
	return nodes.get(uid)


func record_for(uid: String) -> VaelmoraPropRecord:
	return records.get(uid)


func all_uids() -> Array:
	return nodes.keys()


func near(point: Vector3, radius: float) -> Array[String]:
	var found: Array[String] = []
	var cell := Vector2i(int(floorf(point.x / CELL)), int(floorf(point.z / CELL)))
	var span := int(ceilf(radius / CELL))
	for z in range(cell.y - span, cell.y + span + 1):
		for x in range(cell.x - span, cell.x + span + 1):
			for uid in grid.get(Vector2i(x, z), []):
				if not found.has(uid):
					found.append(uid)
	return found


func spacing_blocked(point: Vector3, radius: float, ignore_uid: String = "") -> bool:
	for uid in near(point, radius):
		if uid == ignore_uid:
			continue
		var node: Node3D = nodes.get(uid)
		if node and is_instance_valid(node) and node.global_position.distance_to(point) < radius:
			return true
	return false


func collider_overlap(transform: Transform3D, half: Vector3, ignore_uid: String = "") -> Array[Dictionary]:
	# A box probe against live collision is a fast proxy for interpenetration.
	# Props carry trimesh bodies from import_prop_collision.gd, so a hit here
	# means the walker would snag on the placement.
	var found: Array[Dictionary] = []
	var space := level.get_tree().root.get_world_3d().direct_space_state
	var shape := BoxShape3D.new()
	shape.size = Vector3(maxf(half.x, 0.2), maxf(half.y, 0.2), maxf(half.z, 0.2)) * 2.0
	var query := PhysicsShapeQueryParameters3D.new()
	query.transform = transform
	query.shape = shape
	query.collide_with_bodies = true
	query.collide_with_areas = false
	for hit in space.intersect_shape(query, 32):
		var collider: Node = hit.get("collider")
		if collider == null or not is_instance_valid(collider):
			continue
		var uid := bridge.uid_of(collider)
		if uid == ignore_uid:
			continue
		found.append({"uid": uid, "node": collider, "position": hit.get("position", transform.origin)})
	return found


func footprint_half(path: String, scale: Vector3 = Vector3.ONE) -> Vector3:
	var box := bounds_of(path)
	return Vector3(maxf(box.size.x, 0.4), maxf(box.size.y, 0.4), maxf(box.size.z, 0.4)) * 0.5 * scale


func obstacle_for(node: Node3D) -> NavigationObstacle3D:
	if not navigation_ready or node == null:
		return null
	var probe := node.get_node_or_null("DevNavObstacle") as NavigationObstacle3D
	if probe:
		return probe
	probe = NavigationObstacle3D.new()
	probe.name = "DevNavObstacle"
	node.add_child(probe)
	return probe


func clear() -> void:
	# Only nodes in the placement container belong to the editor. The registry
	# also contains references to authored scenery and its nested lights.
	if is_instance_valid(container):
		for prop in container.get_children():
			container.remove_child(prop)
			prop.queue_free()
	nodes.clear()
	records.clear()
	grid.clear()


func _grid_insert(uid: String, point: Vector3) -> void:
	var cell := Vector2i(int(floorf(point.x / CELL)), int(floorf(point.z / CELL)))
	var bucket: Array = grid.get(cell, [])
	if not bucket.has(uid):
		bucket.append(uid)
	grid[cell] = bucket


func _grid_erase(uid: String) -> void:
	for cell in grid.keys():
		var bucket: Array = grid[cell]
		if bucket.has(uid):
			bucket.erase(uid)
			if bucket.is_empty():
				grid.erase(cell)


func _grid_move(uid: String, point: Vector3) -> void:
	_grid_erase(uid)
	_grid_insert(uid, point)


# Cells only narrow the search; the pick is a distance test against the live node,
# since an adopted scene prop can move without going through apply_transform.
func nearest(point: Vector3, radius: float) -> String:
	var best := ""
	var best_distance := radius
	for uid in near(point, radius):
		var node := nodes.get(uid) as Node3D
		if node == null or not is_instance_valid(node):
			_grid_erase(uid)
			continue
		var distance := node.global_position.distance_to(point)
		if distance < best_distance:
			best_distance = distance
			best = uid
	return best


func _unique_name(base: String, uid: String) -> String:
	var stem := base.left(44) if not base.is_empty() else "Prop"
	# An undone prop is only queue_freed, so its name can still be taken when redo
	# spawns the same record; the uid alone cannot break that tie.
	var candidate := StringName("%s_%s" % [stem, uid]) if not uid.is_empty() else StringName(stem)
	var suffix := 0
	while container.has_node(NodePath(candidate)) and suffix < NAME_ATTEMPTS:
		suffix += 1
		candidate = StringName("%s_%s_%d" % [stem, uid, suffix])
	return String(candidate)
