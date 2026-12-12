extends RefCounted

const RIM := preload("res://terrain/atmosphere/interactable_rim.tres")

static func apply(root: Node3D) -> void:
	var asset := root.scene_file_path.get_file().to_lower()
	# Beds already say what they are through their own state glow. A fresnel
	# outline on top of that drew a hard teal edge around every cap while the
	# cap itself stayed dark, which read as an edge-detect pass rather than as a
	# highlight - and it broke the rule the rest of the scene follows, where
	# objects are lit by gradients.
	if asset.contains("mushroom_bed"):
		return
	var eligible := root.is_in_group(&"interactable") or root.is_in_group(&"resource_pickup")
	for family in ["basket", "chest", "folded_leather", "guano_mound", "dead_athropod"]:
		if asset.contains(family):
			eligible = true
			break
	if not eligible:
		return
	var meshes := root.find_children("*", "MeshInstance3D", true, false)
	if root is MeshInstance3D:
		meshes.append(root)
	for mesh: MeshInstance3D in meshes:
		if mesh.material_overlay == null:
			mesh.material_overlay = RIM
