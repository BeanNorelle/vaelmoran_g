@tool
extends Node3D
class_name VaelmoraWildCremini

# A patch of wild Cremini: a few brown caps on pale stems, grown from a seed so
# every patch differs. The survival loop harvests a patch (one Cremini per cap)
# and regrows it; `caps_left` shows that many caps.
#
# The caps are real child nodes saved in the scene, not made at runtime, so
# anything that walks the level's meshes on _ready (the interactable rim
# highlight) finds them. Press "Rebuild" in the inspector, or call build(),
# after changing the count, seed or spread.

const CAP_MESH := preload("res://terrain/shelf/cremini_cap.tres")
const STEM_MESH := preload("res://terrain/shelf/cremini_stem.tres")

@export_range(1, 12) var caps := 4
@export var growth_seed := 1
## How far caps spread from the patch centre, in metres.
@export_range(0.1, 2.0, 0.05) var spread := 0.45
@export var rebuild := false:
	set(value):
		if value and is_inside_tree():
			build()
@export var caps_left := -1:
	set(value):
		caps_left = value
		if is_node_ready():
			_show()


func _ready() -> void:
	_show()


func build() -> void:
	for child in get_children():
		if child.name.begins_with("Cap"):
			remove_child(child)
			child.free()
	var rng := RandomNumberGenerator.new()
	rng.seed = growth_seed
	var owner_node := owner if owner != null else self
	for i in caps:
		var cap := Node3D.new()
		cap.name = "Cap%d" % (i + 1)
		var angle := rng.randf() * TAU
		var reach := spread * sqrt(rng.randf())
		var size := rng.randf_range(0.65, 1.15) * (1.15 if i == 0 else 1.0)
		var stem_height := rng.randf_range(0.12, 0.2) * size
		cap.position = Vector3(cos(angle) * reach, 0.0, sin(angle) * reach)
		# Caps lean out from the cluster, as they push for room.
		cap.rotation = Vector3(rng.randf_range(-0.22, 0.22), rng.randf() * TAU, rng.randf_range(-0.22, 0.22))
		add_child(cap)
		cap.owner = owner_node
		var stem := MeshInstance3D.new()
		stem.name = "Stem"
		stem.mesh = STEM_MESH
		stem.scale = Vector3(size, stem_height / 0.1, size)
		stem.position.y = stem_height * 0.5
		cap.add_child(stem)
		stem.owner = owner_node
		var top := MeshInstance3D.new()
		top.name = "Top"
		top.mesh = CAP_MESH
		top.scale = Vector3(size, size * rng.randf_range(0.8, 1.0), size)
		top.position.y = stem_height
		cap.add_child(top)
		top.owner = owner_node


func _show() -> void:
	var n := 0
	for child in get_children():
		if child.name.begins_with("Cap"):
			(child as Node3D).visible = caps_left < 0 or n < caps_left
			n += 1


func cap_count() -> int:
	var n := 0
	for child in get_children():
		if child.name.begins_with("Cap"):
			n += 1
	return n
