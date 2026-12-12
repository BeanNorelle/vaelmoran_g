extends RefCounted
class_name VaelmoraLayoutStore

# Reads and writes the sidecar layout, then reconciles it with the live level.
# The level scene is never rewritten: placed props live in a container the editor
# owns, and hand-placed scene props are stored as path-keyed overrides, so
# basin_sculpt.tscn stays the source of truth for what exists.
const LayoutScript := preload("res://editor/DevLayout.gd")
const RecordScript := preload("res://editor/PropRecord.gd")

const PROJECT_DIR := "res://terrain"
const FALLBACK_DIR := "user://"

var level_scene := ""
var saved_to := ""
var baseline: Dictionary = {}
var missing: Array[String] = []


func bind_level(level: Node) -> void:
	level_scene = level.scene_file_path
	if level_scene.is_empty():
		level_scene = String(level.name)


func layout_path() -> String:
	var stem := level_scene.get_file().get_basename()
	if stem.is_empty():
		stem = "level"
	return "%s/dev_layout_%s.tres" % [PROJECT_DIR, stem.to_snake_case()]


# res:// is only writable when the project is running from source, which is the
# case for a debug-gated tool; exported builds fall through to user://.
func fallback_path() -> String:
	var name := layout_path().get_file()
	return FALLBACK_DIR.path_join(name)


func save(layout: VaelmoraDevLayout) -> String:
	layout.version = LayoutScript.VERSION
	layout.level_scene = level_scene
	layout.last_saved = Time.get_datetime_string_from_system(false, true)
	var target := layout_path()
	var error := ResourceSaver.save(layout, target)
	if error != OK:
		target = fallback_path()
		error = ResourceSaver.save(layout, target)
	if error != OK:
		return "Could not write the layout (%s)." % error_string(error)
	saved_to = target
	return ""


# A missing file is not an error: the first session on a fresh level has none.
func load_layout() -> VaelmoraDevLayout:
	missing.clear()
	for candidate in [layout_path(), fallback_path()]:
		# The resource cache can still know a file that has since been deleted, and
		# loading that reports engine errors before failing.
		if not FileAccess.file_exists(candidate):
			continue
		var resource: Resource = ResourceLoader.load(candidate, "", ResourceLoader.CACHE_MODE_REPLACE)
		var layout := resource as VaelmoraDevLayout
		if layout == null:
			continue
		saved_to = candidate
		if layout.version != LayoutScript.VERSION:
			push_warning("Construction Mode: layout %s was written by version %d." % [candidate, layout.version])
		if not layout.level_scene.is_empty() and layout.level_scene != level_scene:
			push_warning("Construction Mode: layout targets %s, not %s." % [layout.level_scene, level_scene])
		layout.rebuild_index()
		return layout
	return null


func apply(layout: VaelmoraDevLayout, factory: VaelmoraPropFactory, level: Node) -> Dictionary:
	factory.clear()
	missing.clear()
	var report := {"placed": 0, "adopted": 0, "missing": 0}
	for record in layout.props:
		if record.is_scene_prop():
			var node: Node3D = level.get_node_or_null(record.node_path)
			if node == null:
				missing.append(str(record.node_path))
				report.missing += 1
				continue
			capture(level, node)
			node.global_transform = record.transform
			node.visible = record.visible
			if factory.adopt(record) != null:
				report.adopted += 1
		else:
			if record.scene_path.is_empty() or factory.scene(record.scene_path) == null:
				missing.append(record.scene_path)
				report.missing += 1
				continue
			if factory.spawn(record) != null:
				report.placed += 1
	return report


# Overrides are applied on top of authored transforms, so the authored value has
# to be remembered before the first override to make a revert possible.
func capture(level: Node, node: Node3D) -> void:
	var path: NodePath = level.get_path_to(node)
	if baseline.has(path):
		return
	baseline[path] = {"transform": node.global_transform, "visible": node.visible}


func scene_record(layout: VaelmoraDevLayout, level: Node, node: Node3D) -> VaelmoraPropRecord:
	var path: NodePath = level.get_path_to(node)
	var existing := layout.scene_record(path)
	if existing != null:
		return existing
	capture(level, node)
	var record: VaelmoraPropRecord = RecordScript.new()
	record.origin = VaelmoraPropRecord.Origin.SCENE
	record.uid = layout.next_uid("s")
	record.node_path = path
	record.parent_path = NodePath(path.get_concatenated_names())
	record.transform = node.global_transform
	record.visible = node.visible
	record.category = category_of_scene(node)
	layout.add_record(record)
	return record


func category_of_scene(node: Node3D) -> int:
	# The level groups its authored content by container name, which is the only
	# category signal available for a hand-placed prop.
	var probe: Node = node
	while probe != null and probe.get_parent() != null:
		var label := String(probe.name).to_lower()
		for key in CATEGORY_HINTS:
			if label.contains(String(key)):
				return CATEGORY_HINTS[key]
		probe = probe.get_parent()
	return VaelmoraAssetLibrary.Category.MISC_PROP


const CATEGORY_HINTS := {
	"dwelling": VaelmoraAssetLibrary.Category.DWELLING,
	"mushroom": VaelmoraAssetLibrary.Category.DWELLING,
	"carapace": VaelmoraAssetLibrary.Category.CARCASS,
	"guano": VaelmoraAssetLibrary.Category.GUANO_DEPOSIT,
	"mycelium": VaelmoraAssetLibrary.Category.MYCELIUM_NETWORK,
	"spore": VaelmoraAssetLibrary.Category.SPORE_ACCUMULATION,
	"crag": VaelmoraAssetLibrary.Category.GEOLOGY,
	"shale": VaelmoraAssetLibrary.Category.GEOLOGY,
	"rock": VaelmoraAssetLibrary.Category.GEOLOGY,
}


# Hands a scene prop back to the level and forgets the override.
func revert(layout: VaelmoraDevLayout, factory: VaelmoraPropFactory, level: Node) -> int:
	var restored := 0
	for path in baseline.keys():
		var node := level.get_node_or_null(path) as Node3D
		if node == null:
			continue
		node.global_transform = baseline[path].transform
		node.visible = baseline[path].visible
		restored += 1
	for record in layout.props.filter(func(r): return r.is_scene_prop()):
		factory.deregister(record.uid)
		layout.erase_record(record.uid)
	baseline.clear()
	return restored


# Records and nodes can drift if a prop is moved outside the editor's own
# commands, so refresh every live transform before writing.
func sync(factory: VaelmoraPropFactory, layout: VaelmoraDevLayout) -> void:
	for record in layout.props:
		var node: Node3D = factory.node_for(record.uid)
		if node and is_instance_valid(node) and node.name != "Ghost":
			record.transform = node.global_transform
			record.visible = node.visible
