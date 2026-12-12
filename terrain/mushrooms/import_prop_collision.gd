@tool
extends EditorScenePostImport

func _post_import(scene: Node) -> Object:
	var meshes := scene.find_children("*", "MeshInstance3D", true, false)
	if scene is MeshInstance3D:
		meshes.append(scene)
	for node in meshes:
		var mesh_instance := node as MeshInstance3D
		if mesh_instance.mesh == null or mesh_instance.get_node_or_null("PropCollision"):
			continue
		var shape := mesh_instance.mesh.create_trimesh_shape()
		if shape == null:
			push_error("Could not bake collision for %s in %s" % [node.name, get_source_file()])
			continue
		var body := StaticBody3D.new()
		body.name = "PropCollision"
		mesh_instance.add_child(body)
		body.owner = scene
		var collider := CollisionShape3D.new()
		collider.shape = shape
		body.add_child(collider)
		collider.owner = scene
	return scene
