extends Resource
class_name VaelmoraDevLayout

# Persistent state for the in-game Construction Mode. Written to
# res://terrain/dev_layout_<level>.tres so design work survives restarts without
# ever rewriting the hand-authored level scene.
const VERSION := 3

@export var version: int = VERSION
@export var level_scene: String = ""
@export var props: Array[VaelmoraPropRecord] = []
@export var keepout: Array[Dictionary] = []
@export var environment: Dictionary = {}
@export var terrain_edited: bool = false
@export var last_saved: String = ""

var _counter := 0
var index: Dictionary = {}


func rebuild_index() -> void:
	index.clear()
	_counter = 0
	for record in props:
		index[record.uid] = record
		var parts := record.uid.rsplit("-", false, 1)
		if parts.size() == 2:
			_counter = maxi(_counter, int(parts[1]) + 1)


func next_uid(prefix: String = "p") -> String:
	if index.is_empty() and not props.is_empty():
		rebuild_index()
	while index.has("%s-%04d" % [prefix, _counter]):
		_counter += 1
	return "%s-%04d" % [prefix, _counter]


func find_record(uid: String) -> VaelmoraPropRecord:
	var found: VaelmoraPropRecord = index.get(uid)
	return found


func add_record(record: VaelmoraPropRecord) -> void:
	props.append(record)
	index[record.uid] = record


func erase_record(uid: String) -> VaelmoraPropRecord:
	var record: VaelmoraPropRecord = index.get(uid)
	if record == null:
		return null
	props.erase(record)
	index.erase(uid)
	return record


func records_in_category(category: int) -> Array[VaelmoraPropRecord]:
	var found: Array[VaelmoraPropRecord] = []
	for record in props:
		if record.category == category:
			found.append(record)
	return found


func placed_count() -> int:
	var total := 0
	for record in props:
		if record.origin == VaelmoraPropRecord.Origin.PLACED:
			total += 1
	return total


func scene_record(path: NodePath) -> VaelmoraPropRecord:
	for record in props:
		if record.origin == VaelmoraPropRecord.Origin.SCENE and record.node_path == path:
			return record
	return null


func keepout_hit(point: Vector3, margin: float = 0.0) -> String:
	for zone in keepout:
		var centre: Vector3 = zone.get("position", Vector3.INF)
		if centre.is_finite() and Vector2(point.x - centre.x, point.z - centre.z).length() <= float(zone.get("radius", 0.0)) + margin:
			return String(zone.get("name", "protected volume"))
	return ""


func to_dict() -> Dictionary:
	var records := []
	for record in props:
		records.append(record.to_dict())
	return {
		"version": version, "level_scene": level_scene, "props": records,
		"keepout": keepout.duplicate(true), "environment": environment.duplicate(true),
		"terrain_edited": terrain_edited,
	}


static func from_dict(data: Dictionary) -> VaelmoraDevLayout:
	var layout := VaelmoraDevLayout.new()
	layout.version = int(data.get("version", VERSION))
	layout.level_scene = String(data.get("level_scene", ""))
	var saved_environment: Dictionary = data.get("environment", {})
	layout.environment = saved_environment.duplicate(true)
	var saved_keepout: Array = data.get("keepout", [])
	layout.keepout = saved_keepout.duplicate(true)
	layout.terrain_edited = bool(data.get("terrain_edited", false))
	for raw in data.get("props", []):
		var record := VaelmoraPropRecord.new()
		record.origin = int(raw.get("origin", 0))
		record.uid = String(raw.get("uid", ""))
		record.scene_path = String(raw.get("scene_path", ""))
		record.node_path = NodePath(String(raw.get("node_path", "")))
		record.parent_path = NodePath(String(raw.get("parent_path", "")))
		record.transform = raw.get("transform", Transform3D.IDENTITY)
		record.visible = bool(raw.get("visible", true))
		record.category = int(raw.get("category", 8))
		record.note = String(raw.get("note", ""))
		record.properties = raw.get("properties", {}).duplicate(true)
		layout.props.append(record)
	layout.rebuild_index()
	return layout
