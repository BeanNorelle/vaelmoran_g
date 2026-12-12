extends Resource
class_name VaelmoraPropRecord

# One entry in a Construction Mode layout. PLACED records own a node that the
# editor instantiates under the props container; SCENE records hold only the
# delta against a prop that basin_sculpt.tscn already places by hand, so the
# level scene stays the source of truth for what exists.
enum Origin { PLACED, SCENE }

const AssetEntryScript := preload("res://editor/AssetEntry.gd")

@export var origin: Origin = Origin.PLACED
@export var uid: String = ""
@export var scene_path: String = ""
@export var node_path: NodePath
@export var parent_path: NodePath
@export var transform: Transform3D = Transform3D.IDENTITY
@export var visible: bool = true
@export var category: int = 8
@export var note: String = ""
@export var properties: Dictionary = {}
@export var placed_at: String = ""

func is_scene_prop() -> bool:
	return origin == Origin.SCENE

func asset_path() -> String:
	return scene_path if origin == Origin.PLACED else String(node_path)

func display_name() -> String:
	if not scene_path.is_empty():
		return AssetEntryScript.display_name_for(scene_path)
	var names := String(node_path).split("/", false)
	return names[names.size() - 1] if not names.is_empty() else String(node_path)

func duplicate_record() -> VaelmoraPropRecord:
	var copy := VaelmoraPropRecord.new()
	copy.origin = origin
	copy.uid = uid
	copy.scene_path = scene_path
	copy.node_path = node_path
	copy.parent_path = parent_path
	copy.transform = transform
	copy.visible = visible
	copy.category = category
	copy.note = note
	copy.properties = properties.duplicate(true)
	copy.placed_at = placed_at
	return copy

func to_dict() -> Dictionary:
	return {
		"origin": origin, "uid": uid, "scene_path": scene_path,
		"node_path": String(node_path), "parent_path": String(parent_path),
		"transform": transform, "visible": visible, "category": category,
		"note": note, "properties": properties.duplicate(true),
	}

func apply_property(node: Node) -> void:
	for key in properties:
		# set() reports failure instead of erroring, so an unknown or renamed
		# property in an older layout cannot break instantiation.
		if not (key in node):
			push_warning("Construction Mode: %s has no property %s" % [node.name, key])
			continue
		node.set(StringName(key), properties[key])
