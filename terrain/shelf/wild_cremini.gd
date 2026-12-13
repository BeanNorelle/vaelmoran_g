@tool
extends Node3D
class_name VaelmoraWildCremini

# A patch of wild Cremini: one cluster model (wild_cremini_large_01 or
# wild_cremini_small_01) as a child, plus how many Cremini it yields when full.
# The survival loop picks a patch and regrows it a cap at a time through
# `caps_left`: a picked patch is bare, and the cluster pushes back up, small at
# first, reaching full size when every cap has returned.

## Cremini a full patch yields.
@export_range(1, 12) var caps := 4
## A faint warm glow, so the caps read in the dark the way the Bio-Lume does,
## but in their own colour. Applied to copies of the model's materials at
## runtime, so the imported model stays untouched.
@export_range(0.0, 2.0, 0.05) var glow := 0.18
## Caps currently grown; -1 means full (the editor's view).
@export var caps_left := -1:
	set(value):
		caps_left = value
		if is_node_ready():
			_show()

var _full_scale := {}


func _ready() -> void:
	for child in get_children():
		if child is Node3D:
			_full_scale[child] = (child as Node3D).scale
	# Runtime only, so the editor never saves the copies into the scene.
	if glow > 0.0 and not Engine.is_editor_hint():
		for mesh: MeshInstance3D in find_children("*", "MeshInstance3D", true, false):
			for i in mesh.mesh.get_surface_count():
				var source := mesh.get_active_material(i) as StandardMaterial3D
				if source == null:
					continue
				var warm := source.duplicate() as StandardMaterial3D
				warm.emission_enabled = true
				warm.emission = Color(0.51, 0.39, 0.3)  # chestnut, #82634D
				warm.emission_texture = source.albedo_texture
				warm.emission_energy_multiplier = glow
				mesh.set_surface_override_material(i, warm)
	_show()


func cap_count() -> int:
	return caps


func _show() -> void:
	# Never resize in the editor: the scale would be saved into the scene.
	if Engine.is_editor_hint():
		return
	var grown := 1.0 if caps_left < 0 else clampf(float(caps_left) / caps, 0.0, 1.0)
	for child in _full_scale:
		var node := child as Node3D
		node.visible = grown > 0.0
		node.scale = _full_scale[child] * lerpf(0.45, 1.0, grown)
