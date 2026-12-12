@tool
extends "res://characters/import_walker.gd"

# Vaelmoran female (exported from vaelmoran_female_165.blend). Same Mixamo rig
# and drift removal as the old walker; the idle's prompt-length name is
# shortened so code can refer to it.

const RENAME := {
	"a relax idle standing animation_ still occasionally shifting we": &"idle",
}

func _post_import(scene: Node) -> Object:
	super._post_import(scene)
	var player: AnimationPlayer = scene.get_node("AnimationPlayer")
	var library := player.get_animation_library(&"")
	for old in RENAME:
		if library.has_animation(old):
			library.rename_animation(old, RENAME[old])
	return scene
