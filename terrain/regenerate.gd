@tool
extends EditorScript

func _run() -> void:
	preload("res://terrain/baker.gd").new().bake()
	get_editor_interface().get_resource_filesystem().scan()
