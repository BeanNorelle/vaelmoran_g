extends SceneTree

# Dev tool: repaints the fungal-network ground layer (Terrain3D texture 4) in
# the Mycelial Shelf clearing so the mycelium gathers where it feeds - thick
# along the fallen trunk, in rings round the trunk fragments and Cremini
# patches - and fades to bare cavern ground in between, instead of covering the
# clearing evenly. Reads the trunk and patches from the scenes, so re-run it
# after moving them. Safe to re-run: it rewrites the layer, it doesn't add.
#
#   godot --headless --path . -s res://tools/level/paint_shelf_mycelium.gd [-- --dry]
#
# Close or reload the basin in the editor afterwards, or the editor's copy of
# the terrain can be saved back over this.

const DATA_DIR := "res://terrain3d_data"
const AREA := Rect2(-34.0, -54.0, 22.0, 19.0)
const TEX_FUNGAL := 4
const TRUNK_NODE := "fallen_fungal_trunk_01"
## The trunk model is 1 m long along its local X before scaling.
const TRUNK_MODEL_LENGTH := 1.0

var _frames := 0
var _scene: Node


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 1:
		_scene = load("res://terrain/basin_sculpt.tscn").instantiate()
		root.add_child(_scene)
		return false
	if _frames < 4:
		return false
	_paint()
	quit()
	return true


func _paint() -> void:
	var dry := OS.get_cmdline_user_args().has("--dry")
	var terrain: Terrain3D = _scene.get_node("Terrain3D")
	var data := terrain.data
	var trunk := _scene.get_node_or_null(TRUNK_NODE) as Node3D
	if trunk == null:
		push_error("PAINT: no %s in the basin" % TRUNK_NODE)
		return
	var half: Vector3 = trunk.global_basis.x * (TRUNK_MODEL_LENGTH * 0.5)
	var end_a := Vector2(trunk.global_position.x - half.x, trunk.global_position.z - half.z)
	var end_b := Vector2(trunk.global_position.x + half.x, trunk.global_position.z + half.z)
	var spots: Array[Vector2] = []
	for node in _scene.find_children("*", "Node3D", true, false):
		if node.is_in_group(&"wild_cremini") or String(node.name).begins_with("Trunk Fragment"):
			var at := (node as Node3D).global_position
			if AREA.has_point(Vector2(at.x, at.z)):
				spots.append(Vector2(at.x, at.z))
	var noise := FastNoiseLite.new()
	noise.seed = 509
	noise.frequency = 0.55
	var spacing := terrain.vertex_spacing
	var thick := 0
	var cleared := 0
	var x := AREA.position.x
	while x <= AREA.end.x:
		var z := AREA.position.y
		while z <= AREA.end.y:
			var at := Vector3(x, 0, z)
			z += spacing
			if is_nan(data.get_height(at)):
				continue
			var p := Vector2(x, at.z)
			var along := Geometry2D.get_closest_point_to_segment(p, end_a, end_b)
			var w := 1.0 - smoothstep(1.3, 3.8, p.distance_to(along))
			for spot in spots:
				w = maxf(w, 0.75 * (1.0 - smoothstep(0.4, 1.9, p.distance_to(spot))))
			# Break it into strands and clumps rather than a smooth halo.
			w = clampf(w * (0.7 + 0.6 * (noise.get_noise_2d(x, at.z) * 0.5 + 0.5)), 0.0, 1.0)
			var painted := data.get_control_overlay_id(at) == TEX_FUNGAL
			if w < 0.06:
				if painted and data.get_control_blend(at) > 0.0:
					cleared += 1
					if not dry:
						data.set_control_blend(at, 0.0)
				continue
			if w > 0.5:
				thick += 1
			if not dry:
				data.set_control_overlay_id(at, TEX_FUNGAL)
				data.set_control_blend(at, w)
		x += spacing
	print("PAINT: %d spots, %d vertices of thick mycelium, %d cleared to bare ground" % [spots.size(), thick, cleared])
	if dry:
		print("PAINT: dry run, nothing saved")
		return
	data.update_maps(Terrain3DRegion.TYPE_CONTROL, true, false)
	for loc in data.get_region_locations():
		data.set_region_modified(loc, true)
	data.save_directory(DATA_DIR)
	print("PAINT: saved ", DATA_DIR)
