extends SceneTree

# Dev tool: sculpts and paints the Mycelial Shelf into the Ash Basin's Terrain3D
# data (res://terrain3d_data), following tools/level/mycelial_shelf_layout.gd.
#
#   godot --headless --path . -s res://tools/level/sculpt_mycelial_shelf.gd [-- --dry] [-- --force]
#
# Close the scene in the editor first (or reload it after), or the editor's copy
# of the terrain can be saved back over this. Run once: it refuses ground that
# is already sculpted unless --force. --dry reports without saving.
#
# Ground: the trail tread follows the layout's heights in low natural steps,
# with broken low ridges along its shoulders; the clearing is a shallow bowl
# with a rim, open toward the trail. Banks fall back to the natural ground over
# a width that grows with the drop, so the trail reads as a rise, not a levee.
# Paint: worn ash on the tread, slate scree only where the new ground is steep
# (banks, ridge crests, the shelf's drop to the ravine), fungal network over the
# clearing.

const Layout := preload("res://tools/level/mycelial_shelf_layout.gd")
const DATA_DIR := "res://terrain3d_data"
const BOUNDS := Rect2(-40.0, -60.0, 72.0, 30.0)
const CORE := 2.6
const STEP := 0.3
const TEX_WORN := 1
const TEX_SLATE := 2
const TEX_FUNGAL := 4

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
	_sculpt()
	quit()
	return true


func _sculpt() -> void:
	var args := OS.get_cmdline_user_args()
	var dry := args.has("--dry")
	var terrain: Terrain3D = _scene.get_node("Terrain3D")
	var data := terrain.data
	var c := Layout.CLEARING
	var centre_now := data.get_height(Vector3(c.x, 0, c.y))
	if absf(centre_now - Layout.FLOOR_HEIGHT) < 0.25 and not args.has("--force"):
		print("SCULPT: the clearing is already at %.2f m - already sculpted. Pass --force to run again." % centre_now)
		return
	var noise := FastNoiseLite.new()
	noise.seed = 1871
	noise.frequency = 0.21
	var ridge_noise := FastNoiseLite.new()
	ridge_noise.seed = 77
	ridge_noise.frequency = 0.09
	var spacing := terrain.vertex_spacing
	var changed := 0
	var biggest := 0.0
	var paint := []  # [position, tread, fungal, sculpted]
	var x := BOUNDS.position.x
	while x <= BOUNDS.end.x:
		var z := BOUNDS.position.y
		while z <= BOUNDS.end.y:
			var at := Vector3(x, 0, z)
			var h0 := data.get_height(at)
			if is_nan(h0):
				z += spacing
				continue
			var p := Vector2(x, z)
			var h := h0
			# Zone C: the clearing bowl.
			var dir := (p - c) if p.distance_to(c) > 0.01 else Vector2.RIGHT
			# Measured against a ragged outline, so the shelf is not a round mesa.
			var r := p.distance_to(c) / Layout.rim_scale(dir)
			var rim := Layout.rim_height(dir)
			var bowl: float
			if r < Layout.FLOOR_RADIUS:
				bowl = Layout.FLOOR_HEIGHT
			else:
				bowl = lerpf(Layout.FLOOR_HEIGHT, rim, smoothstep(Layout.FLOOR_RADIUS, Layout.RIM_RADIUS, r))
			bowl += noise.get_noise_2d(x, z) * 0.14
			var fall_c := minf(3.0 + 1.0 * maxf(0.0, bowl - h0), 6.0)
			var wc := 1.0 - smoothstep(Layout.RIM_RADIUS, Layout.RIM_RADIUS + fall_c, r)
			h = lerpf(h, bowl, wc)
			# Zone B: the trail.
			var near: Array = Layout.nearest_on_trail(p, Layout.TRAIL_SCULPT_FROM)
			var d: float = near[0]
			var base: float = near[1]
			var k := floorf(base / STEP)
			var stepped := STEP * (k + smoothstep(0.62, 1.0, base / STEP - k))
			var target := lerpf(stepped, base, smoothstep(CORE * 0.6, CORE, d))
			# Broken low ridges along both shoulders.
			var ridge := maxf(0.0, ridge_noise.get_noise_1d(near[2]) + 0.15) * 1.1
			target += ridge * exp(-pow((d - 4.3) / 0.95, 2.0))
			target += noise.get_noise_2d(x * 1.7, z * 1.7) * 0.06
			var fall_t := minf(3.0 + 1.2 * maxf(0.0, target - h0), 7.0)
			var wt := 1.0 - smoothstep(CORE, CORE + fall_t, d)
			# Fade the trail in over its first stretch so Zone A stays natural.
			var start: Array = Layout.nearest_on_trail(p, 0)
			if start[2] < 6.0:
				wt *= smoothstep(0.0, 6.0, start[2])
			# Inside the clearing the bowl wins.
			wt *= smoothstep(Layout.RIM_RADIUS - 2.0, Layout.RIM_RADIUS + 0.5, r)
			h = lerpf(h, target, wt)
			if absf(h - h0) > 0.005:
				changed += 1
				biggest = maxf(biggest, absf(h - h0))
				if not dry:
					data.set_height(at, h)
			var tread := (1.0 - smoothstep(CORE * 0.55, CORE + 0.4, d)) * wt
			var fungal := 1.0 - smoothstep(Layout.RIM_RADIUS - 0.5, Layout.RIM_RADIUS + 2.0, r)
			paint.append([at, tread, fungal, maxf(wt, wc)])
			z += spacing
		x += spacing
	if not dry:
		data.update_maps(Terrain3DRegion.TYPE_HEIGHT, true, false)
		# Paint once the new ground exists, so scree goes only where it is steep.
		var slate := 0
		for item: Array in paint:
			var at: Vector3 = item[0]
			var gx := data.get_height(at + Vector3(spacing, 0, 0)) - data.get_height(at - Vector3(spacing, 0, 0))
			var gz := data.get_height(at + Vector3(0, 0, spacing)) - data.get_height(at - Vector3(0, 0, spacing))
			var slope := Vector2(gx, gz).length() / (2.0 * spacing)
			var steep: float = smoothstep(0.55, 1.1, slope) * float(item[3])
			if steep > 0.3:
				slate += 1
			_paint(data, at, {TEX_WORN: item[1], TEX_SLATE: steep, TEX_FUNGAL: item[2]})
		print("SCULPT: scree on %d steep vertices" % slate)
	print("SCULPT: %d vertices changed, largest change %.2f m" % [changed, biggest])
	if dry:
		print("SCULPT: dry run, nothing saved")
		return
	data.update_maps(Terrain3DRegion.TYPE_MAX, true, false)
	data.calc_height_range(true)
	for loc in data.get_region_locations():
		data.set_region_modified(loc, true)
	data.save_directory(DATA_DIR)
	print("SCULPT: saved ", DATA_DIR)


func _paint(data: Terrain3DData, at: Vector3, layers: Dictionary) -> void:
	var best := -1
	var best_w := 0.12
	for id in layers:
		if layers[id] > best_w:
			best = id
			best_w = layers[id]
	if best < 0:
		return
	# Keep what is painted there as the base and lay the new layer over it.
	data.set_control_overlay_id(at, best)
	data.set_control_blend(at, maxf(data.get_control_blend(at) if data.get_control_overlay_id(at) == best else 0.0, clampf(best_w, 0.0, 1.0)))
