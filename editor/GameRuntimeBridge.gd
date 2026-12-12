extends RefCounted
class_name VaelmoraRuntimeBridge

# Isolates every gameplay system Construction Mode has to quiet down: walker
# locomotion, the spore survival field, atmosphere driving and any AI body. Nodes
# are parked by process_mode rather than freed, so resuming restores exact state
# and no gameplay logic is duplicated here.
const SIM_GROUPS: PackedStringArray = [&"enemy", &"ai", &"npc", &"vaelmora_sim"]
const FOLLOW_DISTANCE := 80.0

var level: Node
var walker: Node
var field: Node
var atmosphere: Node
var fog_mesh: MeshInstance3D
var survey_camera: Camera3D
var cutaway: Node
var terrain: Terrain3D
var parked: Dictionary = {}
var saved := {}
var playing := false


func bind(node: Node) -> void:
	level = node
	walker = node.get_node_or_null("Spore Field/Walker")
	field = node.get_node_or_null("Spore Field")
	atmosphere = node.get_node_or_null("Atmosphere")
	survey_camera = node.get_node_or_null("Survey Camera") as Camera3D
	cutaway = node.get_node_or_null("Walker Cutaway")
	terrain = node.get_node_or_null("Terrain3D") as Terrain3D
	if walker == null:
		walker = node.find_child("Walker", true, false)
	fog_mesh = null
	if atmosphere != null:
		fog_mesh = atmosphere.get_node_or_null("Visibility") as MeshInstance3D


func targets() -> Array[Node]:
	var found: Array[Node] = []
	if walker != null:
		found.append(walker)
	for body in level.find_children("*", "CharacterBody3D", true, false):
		if body != walker:
			found.append(body)
	for body in level.find_children("*", "RigidBody3D", true, false):
		found.append(body)
	for group in SIM_GROUPS:
		found.append_array(level.get_tree().get_nodes_in_group(group))
	var unique: Array[Node] = []
	for node in found:
		if node is Node and is_instance_valid(node) and not (node is Camera3D) and not unique.has(node):
			unique.append(node)
	return unique


func freeze() -> void:
	parked.clear()
	for node in targets():
		var state := {"mode": node.process_mode}
		# RigidBody3D is the only body with a freeze switch; the rest stop with process mode.
		var body := node as RigidBody3D
		if body:
			state["freeze"] = body.freeze
			body.freeze = true
		parked[node.get_instance_id()] = state
		node.process_mode = Node.PROCESS_MODE_DISABLED
	if walker is CharacterBody3D:
		(walker as CharacterBody3D).velocity = Vector3.ZERO
	for driver in [field, atmosphere, cutaway]:
		if driver:
			saved[driver.get_instance_id()] = driver.process_mode
			driver.process_mode = Node.PROCESS_MODE_DISABLED
	if fog_mesh:
		saved["fog"] = fog_mesh.visible
		fog_mesh.visible = false
	playing = false


func resume() -> void:
	for id in parked:
		var node := instance_from_id(id) as Node
		if node:
			node.process_mode = parked[id]["mode"]
			var body := node as RigidBody3D
			if body and parked[id].has("freeze"):
				body.freeze = parked[id]["freeze"]
	parked.clear()
	for driver in [field, atmosphere, cutaway]:
		if driver and saved.has(driver.get_instance_id()):
			driver.process_mode = saved[driver.get_instance_id()]
	if fog_mesh and saved.has("fog"):
		fog_mesh.visible = saved["fog"]
	playing = true


# Playtest runs inside the live scene rather than by reloading it, which is what
# lets unsaved placement work survive the trip into the player's perspective.
func begin_playtest(at: Vector3) -> bool:
	if walker == null:
		return false
	var landing := at
	if not landing.is_finite():
		var spawn := level.get_node_or_null("Spore Field/Walker Spawn") as Node3D
		landing = spawn.global_position if spawn != null else walker.global_position
	resume()
	landing.y = terrain_height(landing) + 0.12
	walker.global_position = landing
	if walker is CharacterBody3D:
		(walker as CharacterBody3D).velocity = Vector3.ZERO
	if survey_camera:
		survey_camera.current = true
		survey_camera.position = landing + survey_camera.global_basis.z * FOLLOW_DISTANCE
		var follow_size = walker.get("following_view_size")
		if follow_size != null:
			survey_camera.size = float(follow_size)
	if terrain:
		terrain.set_camera(survey_camera)
	playing = true
	return true


func end_playtest() -> void:
	freeze()


func walker_position() -> Vector3:
	return walker.global_position if walker != null else Vector3.ZERO


func terrain_height(point: Vector3) -> float:
	if terrain != null and terrain.data != null:
		var value: float = terrain.data.get_surface_height(point)
		if is_finite(value):
			return value
	if field != null:
		return field.sample(point).r
	return point.y
