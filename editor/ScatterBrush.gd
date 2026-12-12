extends RefCounted
class_name VaelmoraScatterBrush

# Developer-only scatter brush for Construction Mode. Fills a disc or rect with
# weighted prop instances using jittered Poisson-disk sampling, so a region reads
# as an ecosystem rather than a lattice; the optional grid path is jittered and
# still spacing-rejected. Pure math plus injected Callables: no Node is created,
# no terrain type is named and nothing is remembered between calls.
#
# Determinism: one RandomNumberGenerator is seeded from Params.seed_value and
# three sub-streams are drawn from it in a fixed order - probe, geometry, then
# decoration. Draws then follow candidate order: seed darts, the active front in
# acceptance order, the fill spill, or the grid sweep. A committed instance
# spends decoration draws in the order yaw, tilt, asset, scale, and one geometry
# draw per mask coin flip, so results are byte-identical across runs of one
# session for identical Params and identical callbacks. No engine-wide RNG
# (randf/randi) is ever touched, and nothing survives a call to return.

const SHAPE_DISC := 0
const SHAPE_RECT := 1

const K := 24
const MAX_DARTS := 12000
const SEED_DARTS := 24
const GRID_CELLS := 4096
const GRID_JITTER := 0.44
const PROBES := 28
const DENSITY_FLOOR := 0.04
# Hexagonal packing bound scaled to the realised yield of dart-throwing.
const PACKING := 1.1547 * 0.62
# Mirrors TerrainBridge.normal_at's difference step so both tools agree on what
# counts as a slope.
const SLOPE_STEP := 1.0

var height_at: Callable
var slope_at: Callable
var blocked_at: Callable
var keepout_at: Callable
var noise_at: Callable

class Params:
	var seed_value: int = 0
	var center: Vector3 = Vector3.ZERO        # world XZ centre of the scatter region
	var radius: float = 12.0                  # region radius in metres
	var shape: int = 0                        # SHAPE_DISC; see scope note below
	var rect_size: Vector2 = Vector2(24, 24)  # used by SHAPE_RECT
	var density_per_100m2: float = 8.0
	var min_spacing: float = 1.2              # metres between instance origins
	var max_instances: int = 400
	var weight_table: Array = []              # [{ "path": String, "weight": float }]
	var rotation_jitter_degrees: float = 360.0   # full random yaw by default
	var tilt_jitter_degrees: float = 0.0
	var scale_min: float = 0.8
	var scale_max: float = 1.25
	var uniform_scale: bool = true            # keep aspect when false scale each axis independently
	var align_to_slope: bool = true           # orient upright on the terrain normal rather than world up
	var max_slope_degrees: float = 38.0
	var elevation_offset: float = 0.0         # metres above the sampled surface
	var clustering: float = 0.5               # 0 = even coverage, 1 = strong patchy clumps
	var exclusion_noise_threshold: float = -1.0  # -1 disables; otherwise only place where noise > threshold
	var snap_to_grid: float = 0.0             # 0 disables; otherwise jittered grid step in metres

	# shape stays a literal 0 because an inner class cannot see the enclosing
	# class's SHAPE_DISC constant; the value is the same and stays 0 on round trip.


# Resolved working set for a single pass. Every field is already clamped, so the
# sampling helpers never re-derive bounds.
class _Scope:
	var shape := 0
	var center := Vector2.ZERO
	var half := Vector2.ZERO
	var radius := 12.0
	var radius_sq := 144.0
	var area := PI * 144.0
	var step_area := 12.5
	var spacing := 1.2
	var spacing_sq := 1.44
	var clearance := 0.6
	var cell := 0.85
	var snap := 0.0
	var gain := 0.5
	var threshold := -1.0
	var slope_limit := 38.0
	var rotation := 360.0
	var tilt := 0.0
	var scale_low := 0.8
	var scale_high := 1.25
	var uniform_scale := true
	var align := true
	var elevation := 0.0
	var target := 0
	var budget := 0
	var paths := PackedStringArray()
	var weights := PackedFloat32Array()
	var total := 0.0


func generate(params: Params) -> Array:
	var out: Array = []
	if params == null:
		return out
	var scope := _scope_of(params)
	var master := RandomNumberGenerator.new()
	master.seed = params.seed_value
	var probe := RandomNumberGenerator.new()
	probe.seed = master.randi()
	var geom := RandomNumberGenerator.new()
	geom.seed = master.randi()
	var decor := RandomNumberGenerator.new()
	decor.seed = master.randi()
	scope.target = mini(scope.target, maxi(0, int(float(scope.target) * _filter_rate(scope, probe))))
	if scope.target <= 0:
		return out
	var taken: Dictionary = {}
	if scope.snap > 0.0:
		_grid_pass(scope, geom, decor, taken, out)
	else:
		_poisson_pass(scope, geom, decor, taken, out)
	return out


# Cheap upper model of generate(): the same density and packing bounds plus a
# bounded probe of the placement gates, so a preview count cannot disagree with
# what the brush is later able to commit.
func coverage_estimate(params: Params) -> int:
	if params == null or params.max_instances <= 0:
		return 0
	var scope := _scope_of(params)
	if scope.target <= 0:
		return 0
	var master := RandomNumberGenerator.new()
	master.seed = params.seed_value
	var probe := RandomNumberGenerator.new()
	probe.seed = master.randi()
	return clampi(int(float(scope.target) * _filter_rate(scope, probe)), 0, params.max_instances)


func params_to_dict(params: Params) -> Dictionary:
	if params == null:
		return {}
	return {
		"seed_value": params.seed_value,
		"center": [params.center.x, params.center.y, params.center.z],
		"radius": params.radius,
		"shape": params.shape,
		"rect_size": [params.rect_size.x, params.rect_size.y],
		"density_per_100m2": params.density_per_100m2,
		"min_spacing": params.min_spacing,
		"max_instances": params.max_instances,
		"weight_table": params.weight_table.duplicate(true),
		"rotation_jitter_degrees": params.rotation_jitter_degrees,
		"tilt_jitter_degrees": params.tilt_jitter_degrees,
		"scale_min": params.scale_min,
		"scale_max": params.scale_max,
		"uniform_scale": params.uniform_scale,
		"align_to_slope": params.align_to_slope,
		"max_slope_degrees": params.max_slope_degrees,
		"elevation_offset": params.elevation_offset,
		"clustering": params.clustering,
		"exclusion_noise_threshold": params.exclusion_noise_threshold,
		"snap_to_grid": params.snap_to_grid,
	}


func params_from_dict(data: Dictionary) -> Params:
	var params := Params.new()
	if data.is_empty():
		return params
	params.seed_value = _as_int(data.get("seed_value", 0), 0)
	params.center = _as_vector3(data.get("center", Vector3.ZERO), Vector3.ZERO)
	params.radius = _as_float(data.get("radius", 12.0), 12.0)
	# Anything but the disc constant means the rect, so a hand-edited or stale
	# recipe cannot select a shape the sampler does not implement.
	params.shape = SHAPE_RECT if _as_int(data.get("shape", SHAPE_DISC), SHAPE_DISC) != SHAPE_DISC else SHAPE_DISC
	params.rect_size = _as_vector2(data.get("rect_size", Vector2(24, 24)), Vector2(24, 24))
	params.density_per_100m2 = _as_float(data.get("density_per_100m2", 8.0), 8.0)
	params.min_spacing = _as_float(data.get("min_spacing", 1.2), 1.2)
	params.max_instances = _as_int(data.get("max_instances", 400), 400)
	params.weight_table = []
	var table = data.get("weight_table", [])
	if table is Array:
		for entry in table:
			if entry is Dictionary:
				params.weight_table.append({"path": str(entry.get("path", "")), "weight": _as_float(entry.get("weight", 0.0), 0.0)})
			elif entry is String:
				params.weight_table.append({"path": entry, "weight": 1.0})
	params.rotation_jitter_degrees = _as_float(data.get("rotation_jitter_degrees", 360.0), 360.0)
	params.tilt_jitter_degrees = _as_float(data.get("tilt_jitter_degrees", 0.0), 0.0)
	params.scale_min = _as_float(data.get("scale_min", 0.8), 0.8)
	params.scale_max = _as_float(data.get("scale_max", 1.25), 1.25)
	params.uniform_scale = _as_bool(data.get("uniform_scale", true), true)
	params.align_to_slope = _as_bool(data.get("align_to_slope", true), true)
	params.max_slope_degrees = _as_float(data.get("max_slope_degrees", 38.0), 38.0)
	params.elevation_offset = _as_float(data.get("elevation_offset", 0.0), 0.0)
	params.clustering = _as_float(data.get("clustering", 0.5), 0.5)
	params.exclusion_noise_threshold = _as_float(data.get("exclusion_noise_threshold", -1.0), -1.0)
	params.snap_to_grid = _as_float(data.get("snap_to_grid", 0.0), 0.0)
	return params


func _scope_of(params: Params) -> _Scope:
	var s := _Scope.new()
	s.shape = SHAPE_RECT if params.shape == SHAPE_RECT else SHAPE_DISC
	s.center = Vector2(params.center.x, params.center.z)
	s.radius = clampf(params.radius, 0.05, 1000.0)
	s.radius_sq = s.radius * s.radius
	s.half = Vector2(maxf(params.rect_size.x, 0.1) * 0.5, maxf(params.rect_size.y, 0.1) * 0.5)
	s.area = s.radius_sq * PI if s.shape == SHAPE_DISC else s.half.x * s.half.y * 4.0
	s.spacing = clampf(params.min_spacing, 0.05, 50.0)
	s.spacing_sq = s.spacing * s.spacing
	s.clearance = maxf(0.01, s.spacing * 0.5)
	s.cell = s.spacing * 0.7071068
	_density(params, s)
	s.snap = clampf(params.snap_to_grid, 0.0, 100.0) if params.snap_to_grid > 0.0 else 0.0
	s.gain = clampf(params.clustering, 0.0, 1.0)
	s.threshold = params.exclusion_noise_threshold if params.exclusion_noise_threshold >= -1.0 else -1.0
	s.slope_limit = clampf(params.max_slope_degrees, 0.0, 180.0)
	# 360 already means a full spin, so larger yaw ranges would only repeat.
	s.rotation = clampf(params.rotation_jitter_degrees, 0.0, 360.0)
	s.tilt = clampf(params.tilt_jitter_degrees, 0.0, 90.0)
	s.scale_low = maxf(0.01, minf(params.scale_min, params.scale_max))
	s.scale_high = maxf(s.scale_low, maxf(params.scale_min, params.scale_max))
	s.uniform_scale = params.uniform_scale
	s.align = params.align_to_slope
	s.elevation = clampf(params.elevation_offset, -5.0, 5.0)
	_weight_plan(params, s)
	return s


# Target count before the placement gates, from requested density and the hard
# spacing ceiling. _filter_rate trims this with observed pass rates.
func _density(params: Params, s: _Scope) -> void:
	s.step_area = 100.0 / maxf(params.density_per_100m2, 0.001)
	s.target = mini(clampi(int(s.area / maxf(s.step_area, 1e-6)), 0, 65535), params.max_instances)
	s.target = mini(s.target, maxi(0, int(s.area * PACKING / s.spacing_sq)))
	s.budget = mini(MAX_DARTS, maxi(512, s.target * K * 2))


func _weight_plan(params: Params, s: _Scope) -> void:
	var running := 0.0
	var fallback := ""
	var seen := false
	for entry in params.weight_table:
		if not (entry is Dictionary):
			continue
		var path := str(entry.get("path", ""))
		if not seen:
			seen = true
			fallback = path
		var weight := _as_float(entry.get("weight", 0.0), 0.0)
		if weight <= 0.0 or path.is_empty():
			continue
		running += weight
		s.paths.append(path)
		s.weights.append(running)
	if s.paths.is_empty():
		# Empty or all-zero-weight table collapses to one implicit entry - the
		# first listed path, or "" when nothing was listed at all - so a recipe
		# still places something instead of silently emitting nothing.
		s.paths.append(fallback)
		s.weights.append(1.0)
		running = 1.0
	s.total = running


func _poisson_pass(s: _Scope, geom: RandomNumberGenerator, decor: RandomNumberGenerator, taken: Dictionary, out: Array) -> void:
	var placed := PackedVector2Array()
	var front := PackedInt32Array()
	var darts := 0
	# Free darts land across the whole region first. An annulus front only grows
	# from anchors the mask kept, which would strand isolated clumps forever.
	var seeds := clampi(ceili(float(s.target) * 0.2), 4, 32)
	for i in seeds:
		if out.size() >= s.target or darts >= s.budget:
			return
		for attempt in SEED_DARTS:
			darts += 1
			if _try(s, _dart(s, geom), geom, decor, taken, out, placed, front):
				break
	var head := 0
	while head < front.size() and out.size() < s.target and darts < s.budget:
		var anchor := placed[front[head]]
		head += 1
		# Pull a few fronts toward an existing instance so clumping shows up as
		# clumps, not just as sparse ground.
		if s.gain > 0.0 and placed.size() > 1 and geom.randf() < 0.35 * s.gain:
			anchor = placed[geom.randi_range(0, placed.size() - 1)]
		var grown := 0
		for k in K:
			if out.size() >= s.target or darts >= s.budget:
				break
			darts += 1
			var offset := Vector2.from_angle(geom.randf() * TAU) * (s.spacing * geom.randf_range(1.0, 2.0))
			if _try(s, anchor + offset, geom, decor, taken, out, placed, front):
				grown += 1
				if grown >= 2:
					break
	var spill := mini(maxi(0, s.budget - darts), s.target * K)
	for i in spill:
		if out.size() >= s.target:
			return
		darts += 1
		_try(s, _dart(s, geom), geom, decor, taken, out, placed, front)


func _grid_pass(s: _Scope, geom: RandomNumberGenerator, decor: RandomNumberGenerator, taken: Dictionary, out: Array) -> void:
	var placed := PackedVector2Array()
	var front := PackedInt32Array()
	# A step finer than the candidate ceiling is widened; spacing rejection and
	# the jitter below keep the result from ever reading as a lattice.
	var step := maxf(s.snap, sqrt(s.area / float(GRID_CELLS)))
	var reach := Vector2(maxf(s.half.x, s.radius), maxf(s.half.y, s.radius))
	var first := ((s.center - reach) / step).floor()
	var columns := int((2.0 * reach.x) / step) + 3
	var rows := int((2.0 * reach.y) / step) + 3
	var cells := mini(maxi(columns, 1) * maxi(rows, 1), GRID_CELLS)
	var order := PackedInt32Array()
	order.resize(cells)
	for i in cells:
		order[i] = i
	for i in range(cells - 1, 0, -1):
		var j := geom.randi_range(0, i)
		var swap := order[i]
		order[i] = order[j]
		order[j] = swap
	for i in cells:
		if out.size() >= s.target:
			return
		var cell := Vector2(float(order[i] % columns), float(int(order[i] / columns)))
		var wander := Vector2(geom.randf_range(-1.0, 1.0), geom.randf_range(-1.0, 1.0)) * (step * GRID_JITTER)
		_try(s, (first + cell + Vector2(0.5, 0.5)) * step + wander, geom, decor, taken, out, placed, front)


func _try(s: _Scope, p: Vector2, geom: RandomNumberGenerator, decor: RandomNumberGenerator, taken: Dictionary, out: Array, placed: PackedVector2Array, front: PackedInt32Array) -> bool:
	if not _inside(s, p) or not _free(s, p, taken):
		return false
	if not _allows(s, p, geom):
		return false
	var key := Vector2i(floori(p.x / s.cell), floori(p.y / s.cell))
	var bucket: Array = taken.get(key, [])
	bucket.append(p)
	taken[key] = bucket
	placed.append(p)
	front.append(placed.size() - 1)
	out.append(_instance(s, p, decor))
	return true


func _inside(s: _Scope, p: Vector2) -> bool:
	if s.shape == SHAPE_RECT:
		return absf(p.x - s.center.x) <= s.half.x and absf(p.y - s.center.y) <= s.half.y
	return p.distance_squared_to(s.center) <= s.radius_sq


func _dart(s: _Scope, rng: RandomNumberGenerator) -> Vector2:
	if s.shape == SHAPE_RECT:
		return s.center + Vector2(rng.randf_range(-s.half.x, s.half.x), rng.randf_range(-s.half.y, s.half.y))
	return s.center + Vector2.from_angle(rng.randf() * TAU) * (s.radius * sqrt(rng.randf()))


# Bridson cell test: the only self-collision guard, and it keeps the world
# queries off candidates that already overlap a placed origin.
func _free(s: _Scope, p: Vector2, taken: Dictionary) -> bool:
	var key := Vector2i(floori(p.x / s.cell), floori(p.y / s.cell))
	for z in range(key.y - 2, key.y + 3):
		for x in range(key.x - 2, key.x + 3):
			var cell := Vector2i(x, z)
			if not taken.has(cell):
				continue
			var bucket: Array = taken[cell]
			for stored in bucket:
				var point: Vector2 = stored
				if p.distance_squared_to(point) < s.spacing_sq:
					return false
	return true


func _allows(s: _Scope, p: Vector2, geom: RandomNumberGenerator) -> bool:
	if s.gain > 0.0 or s.threshold > -1.0:
		var chance := _mask_chance(s, p)
		if chance <= 0.0:
			return false
		if chance < 1.0 and geom.randf() >= chance:
			return false
	if s.slope_limit < 179.0 and _slope_deg(p) > s.slope_limit:
		return false
	# The two callbacks that can touch a world or physics query run last, on the
	# point that props will actually stand on.
	var at := _world(p)
	if keepout_at.is_valid() and bool(keepout_at.call(at)):
		return false
	return not (blocked_at.is_valid() and bool(blocked_at.call(at, s.clearance)))


func _mask_chance(s: _Scope, p: Vector2) -> float:
	if not noise_at.is_valid():
		# Without a mask source there is nothing to exclude on, so clustering
		# degrades to even coverage rather than rejecting the whole region.
		return 1.0
	var value: float = noise_at.call(p)
	if not is_finite(value):
		return 1.0
	if s.threshold > -1.0 and value <= s.threshold:
		return 0.0
	if s.gain <= 0.0:
		return 1.0
	# clustering mixes "no gate" into a narrowing smoothstep ramp, so 0 stays
	# pure Poisson and 1 keeps only the loud half of the noise field.
	var band := lerpf(1.0, 0.28, s.gain)
	var ramp := clampf((value * 0.5 + 0.5 - (lerpf(0.5, 0.62, s.gain) - band * 0.5)) / band, 0.0, 1.0)
	return lerpf(1.0, ramp * ramp * (3.0 - 2.0 * ramp), s.gain)


func _filter_rate(s: _Scope, probe: RandomNumberGenerator) -> float:
	if not (s.gain > 0.0 or s.threshold > -1.0) and s.slope_limit >= 179.0 and not keepout_at.is_valid() and not blocked_at.is_valid():
		return 1.0
	var total := 0.0
	for i in PROBES:
		var p := _dart(s, probe)
		var weight := _mask_chance(s, p)
		if weight > 0.0 and s.slope_limit < 179.0 and _slope_deg(p) > s.slope_limit:
			weight = 0.0
		if weight > 0.0 and (keepout_at.is_valid() or blocked_at.is_valid()):
			var at := _world(p)
			if keepout_at.is_valid() and bool(keepout_at.call(at)):
				weight = 0.0
			if weight > 0.0 and blocked_at.is_valid() and bool(blocked_at.call(at, s.clearance)):
				weight = 0.0
		total += weight
	return clampf(total / float(PROBES), DENSITY_FLOOR, 1.0)


func _instance(s: _Scope, p: Vector2, decor: RandomNumberGenerator) -> Dictionary:
	var y := _ground(p)
	var origin := Vector3(p.x, y, p.y)
	var up := Vector3.UP
	if s.align:
		var g := _gradient(p, y)
		var normal := Vector3(-g.x, 1.0, -g.y)
		# Flat or non-finite gradients fall back to world up, so the basis below
		# can never be built from a degenerate axis.
		if normal.is_finite() and normal.length_squared() > 0.25:
			up = normal.normalized()
	var yaw := s.rotation * (decor.randf() - 0.5) if s.rotation > 0.0 else 0.0
	var basis := Basis(Quaternion(Vector3.UP, deg_to_rad(yaw)))
	if up != Vector3.UP:
		var lean := Vector3.UP.cross(up)
		var length := lean.length()
		if length > 0.0001:
			basis = Basis(Quaternion(lean / length, acos(clampf(Vector3.UP.dot(up), -1.0, 1.0)))) * basis
	if s.tilt > 0.0:
		basis = basis * Basis(Quaternion(Vector3.RIGHT, deg_to_rad(s.tilt * (decor.randf() * 2.0 - 1.0))))
	return {"path": _pick_path(s, decor), "transform": Transform3D(basis.orthonormalized(), origin + up * s.elevation), "scale": _scale(s, decor)}


func _scale(s: _Scope, decor: RandomNumberGenerator) -> Vector3:
	if s.uniform_scale:
		return Vector3.ONE * decor.randf_range(s.scale_low, s.scale_high)
	return Vector3(decor.randf_range(s.scale_low, s.scale_high), decor.randf_range(s.scale_low, s.scale_high), decor.randf_range(s.scale_low, s.scale_high))


func _pick_path(s: _Scope, decor: RandomNumberGenerator) -> String:
	if s.total <= 0.0 or s.paths.is_empty():
		return ""
	var roll := decor.randf() * s.total
	var index := 0
	while index < s.weights.size() and roll > s.weights[index]:
		index += 1
	return s.paths[mini(index, s.paths.size() - 1)]


func _world(p: Vector2) -> Vector3:
	return Vector3(p.x, _ground(p), p.y)


func _ground(p: Vector2) -> float:
	if not height_at.is_valid():
		return 0.0
	var value: float = height_at.call(Vector3(p.x, 0.0, p.y))
	return value if is_finite(value) else 0.0


func _gradient(p: Vector2, y: float) -> Vector2:
	if not height_at.is_valid():
		return Vector2.ZERO
	var east: float = height_at.call(Vector3(p.x + SLOPE_STEP, y, p.y))
	var west: float = height_at.call(Vector3(p.x - SLOPE_STEP, y, p.y))
	var south: float = height_at.call(Vector3(p.x, y, p.y + SLOPE_STEP))
	var north: float = height_at.call(Vector3(p.x, y, p.y - SLOPE_STEP))
	if not is_finite(east + west + south + north):
		return Vector2.ZERO
	return Vector2((east - west) / (2.0 * SLOPE_STEP), (south - north) / (2.0 * SLOPE_STEP))


# slope_at carries no direction, so on its own it only gates placement; the
# upright axis then comes from height_at, and tilt is left to the jitter.
func _slope_deg(p: Vector2) -> float:
	if slope_at.is_valid():
		var degrees: float = slope_at.call(_world(p))
		return maxf(0.0, degrees) if is_finite(degrees) else 0.0
	return rad_to_deg(atan(_gradient(p, _ground(p)).length()))


func _as_float(value, fallback: float) -> float:
	if value is float:
		return value if is_finite(value) else fallback
	if value is int:
		return float(value)
	if value is bool:
		return 1.0 if value else 0.0
	return fallback


func _as_int(value, fallback: int) -> int:
	if value is int:
		return value
	if value is float:
		return int(value) if is_finite(value) else fallback
	if value is bool:
		return 1 if value else 0
	return fallback


func _as_bool(value, fallback: bool) -> bool:
	if value is bool:
		return value
	if value is int:
		return value != 0
	if value is float:
		return value != 0.0
	return fallback


func _as_vector2(value, fallback: Vector2) -> Vector2:
	if value is Vector2:
		return value if value.is_finite() else fallback
	var parts := _as_array(value)
	if parts.size() >= 2:
		return Vector2(_as_float(parts[0], fallback.x), _as_float(parts[1], fallback.y))
	return fallback


func _as_vector3(value, fallback: Vector3) -> Vector3:
	if value is Vector3:
		return value if value.is_finite() else fallback
	if value is Vector2:
		return Vector3(value.x, fallback.y, value.y) if value.is_finite() else fallback
	var parts := _as_array(value)
	if parts.size() >= 3:
		return Vector3(_as_float(parts[0], fallback.x), _as_float(parts[1], fallback.y), _as_float(parts[2], fallback.z))
	if parts.size() == 2:
		return Vector3(_as_float(parts[0], fallback.x), fallback.y, _as_float(parts[1], fallback.z))
	return fallback


func _as_array(value) -> Array:
	if value is Array:
		return value
	if value is PackedFloat32Array:
		return Array(value)
	return []
