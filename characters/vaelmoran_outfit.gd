extends RefCounted
class_name VaelmoraOutfit

# Dresses a Vaelmoran figure (vaelmoran_female_165.glb) from what is worn.
#
# The glb carries Blender custom properties as glTF extras, which Godot keeps
# as the "extras" metadata on each MeshInstance3D:
#   garment meshes   {"hides_body_parts": "body_torso,body_waist,..."}
#   body pieces      {"body_part": "body_torso"}
# A garment shows when a worn item names it in its catalog "model" field. Body
# pieces start shown and every shown garment hides the pieces it lists, so
# skin under clothing never pokes through.


static func apply(figure: Node, inventory: VaelmoraInventory) -> void:
	var models: Array = []
	for stack in inventory.gear.values():
		if stack != null:
			var model: String = VaelmoraItems.def(stack.id).get("model", "")
			if model != "":
				models.append(model)
	wear(figure, models)


# Shows exactly the named garment meshes and the body pieces they leave bare.
static func wear(figure: Node, models: Array) -> void:
	var wanted := {}
	for model in models:
		wanted[model] = true
	var hidden := {}
	var pieces: Array[MeshInstance3D] = []
	for mesh: MeshInstance3D in figure.find_children("*", "MeshInstance3D", true, false):
		var extras: Variant = mesh.get_meta("extras", null) if mesh.has_meta("extras") else null
		if not extras is Dictionary:
			continue
		if extras.has("hides_body_parts"):
			mesh.visible = wanted.has(String(mesh.name))
			if mesh.visible:
				for part in String(extras.hides_body_parts).split(",", false):
					hidden[part.strip_edges()] = true
		elif extras.has("body_part"):
			pieces.append(mesh)
	for mesh in pieces:
		mesh.visible = not hidden.has(String(mesh.get_meta("extras").body_part))


# Keeps a figure dressed as the inventory changes.
static func follow(figure: Node, inventory: VaelmoraInventory) -> void:
	apply(figure, inventory)
	inventory.changed.connect(func():
		if is_instance_valid(figure):
			apply(figure, inventory))
