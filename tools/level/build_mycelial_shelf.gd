extends SceneTree

# Dev tool: builds res://terrain/shelf/mycelial_shelf.tscn, the blockout of the
# Mycelial Shelf, seating every prop on the sculpted Terrain3D ground (run
# sculpt_mycelial_shelf.gd first). Positions are world space; the Ash Basin
# instances the scene at the origin.
#
#   godot --headless --path . -s res://tools/level/build_mycelial_shelf.gd
#
# It overwrites the shelf scene, so once the shelf has been dressed by hand in
# the editor, edit it there instead of re-running this.
#
# What it places, following tools/level/mycelial_shelf_layout.gd:
#   Zone A/B  violet Bio-Lume clusters along the trail, sparse near the dwelling
#             and denser toward the clearing; every few carry a violet refuge
#             light (blue_refuge group: the night swarm keeps out of its reach
#             and the walker counts as sheltered). Jagged rock spires and cliff
#             slabs on the shoulders, and a larger pair as a gate at the top.
#   Zone C    the fallen stalk with its broken, softly glowing cap (a refuge
#             light, and the landmark that shows over the rim), six wild
#             Cremini patches (group wild_cremini), puffballs, a spiky
#             mushroom, mint sprouts and mycelium mats, and a powder_clear
#             marker so the spore powder stays thin in the clearing.

const Layout := preload("res://tools/level/mycelial_shelf_layout.gd")
const Stalk := preload("res://terrain/shelf/fallen_stalk.gd")
const WildCremini := preload("res://terrain/shelf/wild_cremini.gd")
const OUT := "res://terrain/shelf/mycelial_shelf.tscn"
const STALK_MESH := "res://terrain/shelf/fallen_stalk_mesh.res"

const PURPLE := preload("res://terrain/mushrooms/biolume_purple_01_512.glb")
const PURPLE_SMALL := preload("res://terrain/mushrooms/biolume_purple_02_512.glb")
const MINT := preload("res://terrain/mushrooms/biolume_mint_01_512.glb")
const SPIRES := preload("res://terrain/mushrooms/rock_spires_01_512.glb")
const CLIFF := preload("res://terrain/mushrooms/cliff_face_01_512.glb")
const PUFF := preload("res://terrain/mushrooms/puff_mushroom_02_512.glb")
const SPIKY := preload("res://spiky mushroom 3d model.glb")
const MAT_A := preload("res://terrain/fungal_network_01_512.glb")
const MAT_B := preload("res://terrain/fungal_network_02_512.glb")

const REFUGE_COLOR := Color(0.62, 0.48, 1.0)
const STALK_A := Vector2(-19.6, -46.6)  # torn base, by the north wall
const STALK_B := Vector2(-27.0, -41.8)  # broken top, on the ravine-side rim

var _frames := 0
var _basin: Node
var _data: Terrain3DData
var _root: Node3D


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 1:
		_basin = load("res://terrain/basin_sculpt.tscn").instantiate()
		root.add_child(_basin)
		return false
	if _frames < 4:
		return false
	_data = (_basin.get_node("Terrain3D") as Terrain3D).data
	_build()
	quit()
	return true


func _ground(p: Vector2) -> float:
	return _data.get_height(Vector3(p.x, 0, p.y))


func _add(node: Node, parent: Node = null) -> Node:
	(parent if parent != null else _root).add_child(node)
	node.owner = _root
	return node


func _prop(scene: PackedScene, name: String, p: Vector2, yaw_deg: float, size: Variant, sink := 0.05, parent: Node = null) -> Node3D:
	var node := scene.instantiate() as Node3D
	node.name = name
	_add(node, parent)
	var s: Vector3 = size if size is Vector3 else Vector3.ONE * float(size)
	node.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)).scaled(s), Vector3(p.x, _ground(p) - sink, p.y))
	return node


func _refuge(name: String, at: Vector3, energy := 3.0, reach := 3.8, color := REFUGE_COLOR, parent: Node = null) -> OmniLight3D:
	var light := OmniLight3D.new()
	light.name = name
	light.light_color = color
	light.light_energy = energy
	light.light_specular = 0.3
	light.omni_range = reach
	light.omni_attenuation = 1.2
	_add(light, parent)
	light.add_to_group(&"blue_refuge", true)
	light.global_position = at
	return light


func _build() -> void:
	_root = Node3D.new()
	_root.name = "Mycelial Shelf"
	root.add_child(_root)
	_report_lamps()
	_trail()
	_clearing()
	var packed := PackedScene.new()
	var err := packed.pack(_root)
	if err != OK:
		push_error("pack failed %d" % err)
		return
	err = ResourceSaver.save(packed, OUT)
	print("BUILD: saved %s (%d nodes) - %s" % [OUT, _root.find_children("*", "", true, false).size(), error_string(err)])


func _report_lamps() -> void:
	var lamps := 0
	for light in _basin.find_children("*", "OmniLight3D", true, false):
		var omni := light as OmniLight3D
		if omni.visible and omni.light_cull_mask & 1 and omni.light_energy * omni.omni_range >= 9.6:
			lamps += 1
	print("BUILD: the basin already has %d fog-lifting lamps of 32" % lamps)


# ----------------------------------------------------------------- Zone A / B

func _trail() -> void:
	var trail := _add(Node3D.new()) as Node3D
	trail.name = "Bio-Lume Trail"
	# [metres along, side (-1 north, +1 south), size, refuge light]
	var lumes := [
		[2.5, 1, 0.9, false], [6.5, -1, 0.85, false], [11.0, -1, 1.0, true], [18.5, 1, 0.9, false], [25.0, -1, 1.15, true],
		[30.5, 1, 1.0, false], [35.0, -1, 1.25, true], [38.5, 1, 1.1, false], [41.3, -1, 1.2, false],
		[43.4, 1, 1.4, true],
	]
	var rng := RandomNumberGenerator.new()
	rng.seed = 40
	for i in lumes.size():
		var spec: Array = lumes[i]
		var at: Array = Layout.along_trail(spec[0])
		var p: Vector2 = at[0]
		var dir: Vector2 = at[1]
		var side := Vector2(dir.y, -dir.x) * float(spec[1])
		var spot: Vector2 = p + side * rng.randf_range(3.0, 3.5)
		var lume := _prop(PURPLE, "Trail Lume %d" % (i + 1), spot, rng.randf() * 360.0, spec[2], 0.05, trail)
		if spec[3]:
			_refuge("Refuge Light", lume.global_position + Vector3(0, 1.3 * float(spec[2]), 0), 3.0, 3.8, REFUGE_COLOR, lume)
		# Small companions thicken the glow toward the clearing.
		if spec[0] > 28.0:
			var buddy := spot + dir * rng.randf_range(-1.2, 1.2) + side.normalized() * 0.7
			_prop(PURPLE_SMALL, "Trail Sprout %d" % (i + 1), buddy, rng.randf() * 360.0, 0.45 * float(spec[2]), 0.03, trail)
	# Jagged formations on the shoulders: [metres, side, size, kind]
	var rocks := [
		[7.0, -1, 2.6, "spire"], [13.0, -1, 5.0, "cliff"], [15.5, 1, 2.2, "spire"], [21.5, -1, 3.0, "spire"],
		[26.5, -1, 5.5, "cliff"], [28.5, 1, 2.6, "spire"], [33.5, -1, 3.2, "spire"], [36.5, 1, 2.0, "spire"],
		[40.6, -1, 4.4, "spire"], [40.6, 1, 4.0, "spire"],
	]
	for i in rocks.size():
		var spec: Array = rocks[i]
		var at: Array = Layout.along_trail(spec[0])
		var dir: Vector2 = at[1]
		var side := Vector2(dir.y, -dir.x) * float(spec[1])
		var gate: bool = spec[0] > 40.0
		var spot: Vector2 = at[0] + side * (5.0 if gate else rng.randf_range(5.6, 6.6))
		var yaw := rad_to_deg(-dir.angle()) + (0.0 if spec[3] == "cliff" else rng.randf() * 360.0)
		var kind: PackedScene = CLIFF if spec[3] == "cliff" else SPIRES
		var size: float = spec[2]
		var shape := Vector3(size, size * (0.9 if spec[3] == "cliff" else rng.randf_range(1.0, 1.35)), size * (0.45 if spec[3] == "cliff" else 1.0))
		_prop(kind, ("Gate Spire %d" if gate else "Trail Rock %d") % (i + 1), spot, yaw, shape, 0.35, trail)


# --------------------------------------------------------------------- Zone C

func _clearing() -> void:
	var clearing := _add(Node3D.new()) as Node3D
	clearing.name = "Cremini Clearing"
	var c := Layout.CLEARING
	# The powder stays thin here: the mycelium has pushed it back.
	var clear := Marker3D.new()
	clear.name = "Mycelium Holds The Powder Back"
	_add(clear, clearing)
	clear.add_to_group(&"powder_clear", true)
	clear.set_meta("radius", 9.0)
	clear.set_meta("strength", 0.85)
	clear.global_position = Vector3(c.x, _ground(c), c.y)
	_stalk(clearing)
	# Wild Cremini patches on both sides of the stalk.
	var patches := [
		[Vector2(-20.5, -43.4), 5, 11], [Vector2(-23.5, -41.2), 4, 12], [Vector2(-26.0, -39.9), 3, 13],
		[Vector2(-25.5, -46.0), 4, 14], [Vector2(-22.5, -47.6), 5, 15], [Vector2(-27.5, -44.2), 3, 16],
	]
	for i in patches.size():
		var spec: Array = patches[i]
		var p: Vector2 = spec[0]
		var patch := Node3D.new()
		patch.set_script(WildCremini)
		patch.name = "Wild Cremini %d" % (i + 1)
		_add(patch, clearing)
		patch.add_to_group(&"wild_cremini", true)
		patch.add_to_group(&"resource_pickup", true)
		patch.set("caps", spec[1])
		patch.set("growth_seed", spec[2])
		patch.set("spread", 0.35 + 0.08 * float(spec[1]))
		patch.global_position = Vector3(p.x, _ground(p) - 0.02, p.y)
		patch.call("build")
	# Secondary fungi and decomposing matter.
	_prop(PUFF, "Rim Puffball", Vector2(-19.6, -48.4), 40.0, 0.9, 0.1, clearing)
	_prop(PUFF, "Small Puffball", Vector2(-26.6, -47.9), 200.0, 0.55, 0.06, clearing)
	_prop(SPIKY, "Spiky Cluster", Vector2(-19.4, -39.6), 120.0, 1.1, 0.08, clearing)
	_prop(MINT, "Rim Sprouts North", Vector2(-23.8, -49.6), 10.0, 0.6, 0.03, clearing)
	_prop(MINT, "Rim Sprouts West", Vector2(-29.0, -45.6), 250.0, 0.5, 0.03, clearing)
	_prop(MAT_A, "Mycelium Mat Base", Vector2(-20.8, -45.6), 30.0, Vector3(5.0, 3.0, 5.0), 0.02, clearing)
	_prop(MAT_B, "Mycelium Mat Floor", Vector2(-24.6, -42.6), 160.0, Vector3(4.2, 3.0, 4.2), 0.02, clearing)
	_prop(MAT_A, "Mycelium Mat Rot", Vector2(-27.4, -41.0), 280.0, Vector3(3.4, 3.0, 3.4), 0.02, clearing)


func _stalk(parent: Node3D) -> void:
	var length := STALK_A.distance_to(STALK_B)
	var base_r := 0.62
	var top_r := 0.46
	var bow := 0.55
	var mesh := Stalk.make_mesh(length, base_r, top_r, bow, 9)
	var mat := StandardMaterial3D.new()
	mat.resource_name = "Fallen stalk"
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.82
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.emission_enabled = true
	mat.emission = Color(0.36, 0.42, 0.38)
	mat.emission_energy_multiplier = 0.22
	mesh.surface_set_material(0, mat)
	mesh.resource_name = "Fallen stalk"
	ResourceSaver.save(mesh, STALK_MESH)
	mesh = load(STALK_MESH)
	var body := StaticBody3D.new()
	body.name = "Fallen Stalk"
	_add(body, parent)
	var dir := (STALK_B - STALK_A).normalized()
	var yaw := -dir.angle()
	# Rest it on the ground: the base sits lower in its torn hollow, the top
	# end lies on the higher rim.
	var ya := _ground(STALK_A) + base_r * 0.55
	var yb := _ground(STALK_B) + top_r * 0.6
	var pitch := atan2(yb - ya, length)
	body.transform = Transform3D(Basis(Vector3.UP, yaw) * Basis(Vector3.FORWARD, -pitch), Vector3(STALK_A.x, ya, STALK_A.y))
	var view := MeshInstance3D.new()
	view.name = "Stalk"
	view.mesh = mesh
	_add(view, body)
	var k := 0
	for item: Array in Stalk.collision(length, base_r, top_r, bow):
		var shape := CollisionShape3D.new()
		shape.name = "Hull %d" % (k + 1)
		shape.shape = item[0]
		shape.transform = item[1]
		_add(shape, body)
		k += 1
	# The broken cap lies tipped against the ravine-side rim, gills up and
	# glowing: the landmark that shows over the rim from the trail.
	var cap := Node3D.new()
	cap.name = "Broken Cap"
	_add(cap, body)
	# Upturned: dome down in the dirt, gills facing up and out over the ravine.
	cap.position = Vector3(length + 1.2, 0.55, bow * 0.2)
	cap.rotation = Vector3(deg_to_rad(10.0), 0.0, deg_to_rad(158.0))
	var dome := MeshInstance3D.new()
	dome.name = "Dome"
	var dome_mesh := SphereMesh.new()
	dome_mesh.radius = 1.9
	dome_mesh.height = 1.0
	dome_mesh.is_hemisphere = true
	dome_mesh.radial_segments = 32
	dome_mesh.rings = 8
	var dome_mat := StandardMaterial3D.new()
	dome_mat.albedo_color = Color(0.74, 0.76, 0.68)
	dome_mat.roughness = 0.8
	dome_mat.emission_enabled = true
	dome_mat.emission = Color(0.36, 0.42, 0.38)
	dome_mat.emission_energy_multiplier = 0.22
	dome_mesh.material = dome_mat
	dome.mesh = dome_mesh
	_add(dome, cap)
	var gills := MeshInstance3D.new()
	gills.name = "Glowing Gills"
	var gill_mesh := CylinderMesh.new()
	gill_mesh.top_radius = 1.8
	gill_mesh.bottom_radius = 0.5
	gill_mesh.height = 0.32
	gill_mesh.radial_segments = 32
	var gill_mat := StandardMaterial3D.new()
	gill_mat.albedo_color = Color(0.62, 0.86, 0.9)
	gill_mat.emission_enabled = true
	gill_mat.emission = Color(0.5, 0.86, 0.95)
	gill_mat.emission_energy_multiplier = 1.6
	gill_mesh.material = gill_mat
	gills.mesh = gill_mesh
	gills.position.y = 0.02
	_add(gills, cap)
	var cap_shape := CollisionShape3D.new()
	cap_shape.name = "Cap Hull"
	var cyl := CylinderShape3D.new()
	cyl.radius = 1.85
	cyl.height = 0.9
	cap_shape.shape = cyl
	cap_shape.position.y = 0.3
	_add(cap_shape, cap)
	# The gills' light makes the clearing a refuge too.
	_refuge("Gill Light", cap.global_position + Vector3(0, 1.2, 0), 2.4, 6.0, Color(0.55, 0.84, 0.95), parent)
