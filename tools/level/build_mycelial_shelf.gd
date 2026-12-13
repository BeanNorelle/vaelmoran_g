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
#   Zone C    the fallen fungal trunk lying across the clearing, its flared end
#             on the ravine-side rim beside a lantern-bulb cluster that carries
#             the clearing's refuge light; six wild Cremini patches (group
#             wild_cremini) of large and small clusters; threadcaps, azure
#             gills, hollow blooms and stonebrackets; mint sprouts and mycelium
#             mats; and a powder_clear marker so the spore powder stays thin.
#             Stonebrackets and blooms also grow at the foot of trail rocks.

const Layout := preload("res://tools/level/mycelial_shelf_layout.gd")
const WildCremini := preload("res://terrain/shelf/wild_cremini.gd")
const OUT := "res://terrain/shelf/mycelial_shelf.tscn"

const PURPLE := preload("res://terrain/mushrooms/biolume_purple_01_512.glb")
const PURPLE_SMALL := preload("res://terrain/mushrooms/biolume_purple_02_512.glb")
const MINT := preload("res://terrain/mushrooms/biolume_mint_01_512.glb")
const SPIRES := preload("res://terrain/mushrooms/rock_spires_01_512.glb")
const CLIFF := preload("res://terrain/mushrooms/cliff_face_01_512.glb")
const MAT_A := preload("res://terrain/fungal_network_01_512.glb")
const MAT_B := preload("res://terrain/fungal_network_02_512.glb")
const TRUNK := preload("res://terrain/mushrooms/fallen_fungal_trunk_01.glb")
const CREMINI_LARGE := preload("res://terrain/mushrooms/wild_cremini_large_01.glb")
const CREMINI_SMALL := preload("res://terrain/mushrooms/wild_cremini_small_01.glb")
const LANTERN_BULB := preload("res://terrain/mushrooms/mushroom_lantern_bulb_mushroom.glb")
const THREADCAP := preload("res://terrain/mushrooms/mushroom_wild_threadcap_mushroom_01.glb")
const AZURE_GILL := preload("res://terrain/mushrooms/mushroom_azure_gill.glb")
const HOLLOW_BLOOM := preload("res://terrain/mushrooms/mushroom_hollow_bloom.glb")
const STONEBRACKET := preload("res://terrain/mushrooms/mushroom_stonebracket.glb")
const STONEBRACKET_PALE := preload("res://terrain/mushrooms/mushroom_stonebracket_01.glb")

const REFUGE_COLOR := Color(0.62, 0.48, 1.0)
const TRUNK_A := Vector2(-19.6, -46.6)  # broken end, by the north wall
const TRUNK_B := Vector2(-27.0, -41.8)  # flared end, on the ravine-side rim
## The trunk model is 1 m long along +X with its flare at +X. It lies with the
## flare at TRUNK_B; at this size the flare stays a stump, not a boulder.
const TRUNK_SCALE := 6.6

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
		# Bracket fungi and blooms at the foot of some rocks, on the trail side.
		if i in [0, 3, 6, 8, 9]:
			var foot: Vector2 = spot - side.normalized() * (1.6 if gate else 1.3)
			var fungus: PackedScene = HOLLOW_BLOOM if i == 9 else (STONEBRACKET_PALE if i % 2 == 0 else STONEBRACKET)
			_prop(fungus, "Rock Fungi %d" % (i + 1), foot, yaw + 180.0, 0.9 if gate else 0.75, 0.04, trail)
	# Azure gills where the trail nears the top, opposite the Bio-Lume.
	for spec: Array in [[33.0, 1, 0.9], [37.0, -1, 0.8]]:
		var at: Array = Layout.along_trail(spec[0])
		var dir: Vector2 = at[1]
		var spot: Vector2 = at[0] + Vector2(dir.y, -dir.x) * float(spec[1]) * 3.5
		_prop(AZURE_GILL, "Trail Azure Gill %d" % roundi(spec[0]), spot, rng.randf() * 360.0, spec[2], 0.04, trail)


# --------------------------------------------------------------------- Zone C

## A point beside the trunk: `u` metres from its broken end toward the flare,
## `v` metres to its north-west side (negative: south-east).
func _by_trunk(u: float, v: float) -> Vector2:
	var d := (TRUNK_B - TRUNK_A).normalized()
	return TRUNK_A + d * u + Vector2(d.y, -d.x) * v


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
	_trunk(clearing)
	# Wild Cremini patches on both sides of the trunk: [u, v, large].
	var patches := [
		[1.6, 2.3, true], [3.9, 2.6, false], [5.9, 2.4, false],
		[2.4, -2.5, true], [4.4, -2.7, true], [6.0, -2.3, false],
	]
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	for i in patches.size():
		var spec: Array = patches[i]
		var p := _by_trunk(spec[0], spec[1])
		var large: bool = spec[2]
		var patch := Node3D.new()
		patch.set_script(WildCremini)
		patch.name = "Wild Cremini %d" % (i + 1)
		_add(patch, clearing)
		patch.add_to_group(&"wild_cremini", true)
		patch.add_to_group(&"resource_pickup", true)
		patch.set("caps", 5 if large else 3)
		patch.global_position = Vector3(p.x, _ground(p) - 0.02, p.y)
		var cluster := (CREMINI_LARGE if large else CREMINI_SMALL).instantiate() as Node3D
		cluster.name = "Cluster"
		_add(cluster, patch)
		cluster.rotation.y = rng.randf() * TAU
		cluster.scale = Vector3.ONE * (0.9 if large else 0.8)
	# Secondary fungi and decomposing matter.
	_prop(THREADCAP, "Threadcaps North", Vector2(-24.6, -49.4), 20.0, 1.5, 0.05, clearing)
	_prop(THREADCAP, "Threadcaps Wall", Vector2(-18.9, -48.4), 210.0, 1.1, 0.05, clearing)
	_prop(AZURE_GILL, "Azure Gills West", Vector2(-28.9, -46.3), 120.0, 1.3, 0.05, clearing)
	_prop(AZURE_GILL, "Azure Gills South", Vector2(-21.0, -39.4), 300.0, 1.0, 0.05, clearing)
	_prop(HOLLOW_BLOOM, "Bloom At The Break", _by_trunk(-0.7, 0.9), 75.0, 1.2, 0.05, clearing)
	_prop(HOLLOW_BLOOM, "Bloom On The Rot", _by_trunk(5.0, -1.3), 160.0, 0.8, 0.05, clearing)
	_prop(STONEBRACKET_PALE, "Brackets On The Trunk", _by_trunk(1.4, -1.1), 250.0, 0.9, 0.05, clearing)
	_prop(MINT, "Rim Sprouts North", Vector2(-23.8, -49.6), 10.0, 0.6, 0.03, clearing)
	_prop(MINT, "Rim Sprouts West", Vector2(-29.0, -44.6), 250.0, 0.5, 0.03, clearing)
	_prop(MAT_A, "Mycelium Mat Base", Vector2(-20.8, -45.6), 30.0, Vector3(5.0, 3.0, 5.0), 0.02, clearing)
	_prop(MAT_B, "Mycelium Mat Floor", Vector2(-24.6, -42.6), 160.0, Vector3(4.2, 3.0, 4.2), 0.02, clearing)
	_prop(MAT_A, "Mycelium Mat Rot", Vector2(-27.4, -41.0), 280.0, Vector3(3.4, 3.0, 3.4), 0.02, clearing)
	# The landmark: lantern-bulb caps glowing at the trunk's flared end, a refuge.
	var bulbs := _prop(LANTERN_BULB, "Lantern Bulbs", _by_trunk(9.7, 0.4), 30.0, 1.4, 0.05, clearing)
	_refuge("Bulb Light", bulbs.global_position + Vector3(0, 1.5, 0), 2.6, 6.0, Color(0.5, 0.74, 1.0), clearing)


func _trunk(parent: Node3D) -> void:
	var dir := (TRUNK_B - TRUNK_A).normalized()
	var length := TRUNK_SCALE
	var mid := TRUNK_B - dir * (length * 0.5)
	var ya := _ground(TRUNK_B - dir * length)
	var yb := _ground(TRUNK_B)
	var pitch := atan2(yb - ya, length)
	var body := StaticBody3D.new()
	body.name = "Fallen Fungal Trunk"
	_add(body, parent)
	body.transform = Transform3D(Basis(Vector3.UP, -dir.angle()) * Basis(Vector3.FORWARD, -pitch),
		Vector3(mid.x, (ya + yb) * 0.5 - 0.12 * TRUNK_SCALE * 0.41, mid.y))
	var model := TRUNK.instantiate() as Node3D
	model.name = "Trunk"
	_add(model, body)
	model.scale = Vector3.ONE * TRUNK_SCALE
	# Collision: convex slices fitted to the model, so you walk round the trunk
	# and can't walk through the flare. Built from the mesh, kept unscaled on
	# the body (physics dislikes scaled shapes).
	var points: Array[Vector3] = []
	for mesh_node in model.find_children("*", "MeshInstance3D", true, false):
		var mi := mesh_node as MeshInstance3D
		var to_body := model.transform * _local_to(model, mi)
		for i in mi.mesh.get_surface_count():
			for v: Vector3 in mi.mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]:
				points.append(to_body * v)
	var slices := 6
	var half := 0.5 * TRUNK_SCALE
	var dirs := _directions(40)
	for k in slices:
		var lo := -half + 2.0 * half * k / slices - 0.15
		var hi := -half + 2.0 * half * (k + 1) / slices + 0.15
		var best := {}
		for p in points:
			if p.x < lo or p.x > hi:
				continue
			for j in dirs.size():
				var reach: float = p.dot(dirs[j])
				if not best.has(j) or reach > best[j][0]:
					best[j] = [reach, p]
		if best.size() < 8:
			continue
		var hull := PackedVector3Array()
		for j in best:
			hull.append(best[j][1])
		var shape := ConvexPolygonShape3D.new()
		shape.points = hull
		var col := CollisionShape3D.new()
		col.name = "Hull %d" % (k + 1)
		col.shape = shape
		_add(col, body)
	print("BUILD: trunk %.1f m long, %d mesh points, %d collision slices" % [TRUNK_SCALE, points.size(), slices])


func _local_to(top: Node3D, node: Node3D) -> Transform3D:
	var t := Transform3D.IDENTITY
	var n: Node = node
	while n != top and n is Node3D:
		t = (n as Node3D).transform * t
		n = n.get_parent()
	return t


func _directions(count: int) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var golden := PI * (3.0 - sqrt(5.0))
	for i in count:
		var y := 1.0 - 2.0 * (i + 0.5) / count
		var r := sqrt(1.0 - y * y)
		out.append(Vector3(cos(golden * i) * r, y, sin(golden * i) * r))
	return out
