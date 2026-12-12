extends Node3D

@export_range(0.0, 50.0, 0.5) var view_margin := 10.0
@export_range(11.0, 60.0, 1.0) var burst_interval := 30.0
@export_range(1, 100, 1) var burst_multiplier := 4
const CAP_SURFACES := preload("res://terrain/mushrooms/puff_cap_bursts.res")
const CHECK_INTERVAL := 0.2
const CAP_BURST_GAP := 1.0

var _idle_bounds := AABB()
var _emitters: Array[CPUParticles3D] = []
var _bursts: Array[CPUParticles3D] = []
var _burst_bounds: Array[AABB] = []
var _burst_elapsed: Array[float] = []
var _burst_delays: Array[float] = []
var _burst_time_left: Array[float] = []
var _burst_gap_remaining := 0.0
var _approached := false
var _active := true
var _check_remaining := 0.0
@onready var _burst_template: CPUParticles3D = $"Spore Burst"

func _ready() -> void:
	var cap_points := PackedVector3Array()
	var cap_normals := PackedVector3Array()
	for i in CAP_SURFACES.get_surface_count():
		var cap_arrays := CAP_SURFACES.surface_get_arrays(i)
		cap_points.append_array(cap_arrays[Mesh.ARRAY_VERTEX])
		cap_normals.append_array(cap_arrays[Mesh.ARRAY_NORMAL])
	_idle_bounds = (transform.affine_inverse() * CAP_SURFACES.get_aabb()).grow(0.01)
	var steady_amount := 0
	var steady_points: Array[PackedVector3Array] = []
	var model_directions: Array[Vector3] = []
	for emitter in get_children():
		if emitter != _burst_template:
			_emitters.append(emitter)
			steady_amount += emitter.amount
			steady_points.append(PackedVector3Array())
			model_directions.append((transform.basis * emitter.basis * emitter.direction).normalized())
	# Pick the closest outward stream while retaining horizontal, slowly settling motion.
	for i in cap_points.size():
		var best_stream := 0
		var best_alignment := -INF
		for j in model_directions.size():
			var alignment := cap_normals[i].dot(model_directions[j])
			if alignment > best_alignment:
				best_alignment = alignment
				best_stream = j
		steady_points[best_stream].append(cap_points[i])
	for j in _emitters.size():
		var emitter := _emitters[j]
		var model_to_emitter := (transform * emitter.transform).affine_inverse()
		var emitter_points := model_to_emitter * steady_points[j]
		emitter.emission_points = emitter_points
		var emitter_bounds := AABB(emitter_points[0], Vector3.ZERO)
		for point in emitter_points:
			emitter_bounds = emitter_bounds.expand(point)
		var drift := Vector3(1, 0, 1) * emitter.initial_velocity_max * emitter.lifetime
		drift += 0.5 * emitter.gravity.abs() * emitter.lifetime * emitter.lifetime + Vector3.ONE * 0.01
		emitter.visibility_aabb = AABB(emitter_bounds.position - drift, emitter_bounds.size + 2.0 * drift)
		_idle_bounds = _idle_bounds.merge(emitter.transform * emitter.visibility_aabb)
	_setup_cap_bursts(steady_amount * burst_multiplier)
	_set_active(false)

func _setup_cap_bursts(total_amount: int) -> void:
	var cap_count := CAP_SURFACES.get_surface_count()
	var order := range(cap_count)
	order.shuffle()
	var phase_spacing := maxf(burst_interval / cap_count, CAP_BURST_GAP * 2.0)
	var total_points := 0
	for i in cap_count:
		total_points += CAP_SURFACES.surface_get_array_len(i)
	var assigned_amount := 0
	var assigned_points := 0
	for i in cap_count:
		var burst: CPUParticles3D = _burst_template if i == 0 else _burst_template.duplicate(0)
		if i > 0:
			burst.name = CAP_SURFACES.surface_get_name(i) + " Burst"
			add_child(burst)
		var arrays := CAP_SURFACES.surface_get_arrays(i)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX].duplicate()
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL].duplicate()
		assigned_points += points.size()
		var cumulative_amount := roundi(float(total_amount) * assigned_points / total_points)
		burst.amount = maxi(1, cumulative_amount - assigned_amount)
		assigned_amount = cumulative_amount
		# Baked points use model space, independent of the effect's instance scale and offset.
		var model_to_burst := (transform * burst.transform).affine_inverse()
		for j in points.size():
			points[j] = model_to_burst * points[j]
			normals[j] = (model_to_burst.basis * normals[j]).normalized()
		burst.emission_points = points
		burst.emission_normals = normals
		var bounds := AABB(points[0], Vector3.ZERO)
		for point in points:
			bounds = bounds.expand(point)
		_idle_bounds = _idle_bounds.merge(burst.transform * bounds.grow(0.01))
		# Ignore drag so the bound covers even the longest possible particle flight.
		var travel := burst.initial_velocity_max * burst.lifetime + 0.5 * burst.gravity.length() * burst.lifetime * burst.lifetime + 0.01
		burst.visibility_aabb = bounds.grow(travel)
		_bursts.append(burst)
		_burst_bounds.append(burst.transform * burst.visibility_aabb)
		_burst_elapsed.append(0.0)
		_burst_delays.append((order[i] + randf_range(0.25, 0.75)) * phase_spacing)
		_burst_time_left.append(0.0)
		burst.finished.connect(_stop_burst.bind(i))

func _random_burst_delay() -> float:
	var minimum := maxf(burst_interval * 0.8, _burst_template.lifetime + 1.0)
	return randf_range(minimum, maxf(burst_interval * 1.2, minimum))

func _process(delta: float) -> void:
	_check_remaining -= delta
	if _check_remaining <= 0.0:
		_check_remaining = CHECK_INTERVAL
		var walker := get_tree().current_scene.get_node_or_null("Spore Field/Walker") as Node3D
		if walker and not _bursts.is_empty():
			var offset := walker.global_position - get_parent_node_3d().global_position
			var distance_xz := Vector2(offset.x, offset.z).length()
			if not _approached and distance_xz < 4.7:
				_approached = true
				_burst_delays[0] = 0.0
			elif distance_xz > 7.0:
				_approached = false
		var camera := get_viewport().get_camera_3d()
		_set_active(camera != null and _inside_buffer(camera))
	if not _active:
		return
	_burst_gap_remaining = maxf(0.0, _burst_gap_remaining - delta)
	for i in _bursts.size():
		_burst_time_left[i] = maxf(0.0, _burst_time_left[i] - delta)
		_burst_elapsed[i] += delta
		if _burst_elapsed[i] < _burst_delays[i] or _burst_gap_remaining > 0.0:
			continue
		_burst_elapsed[i] = 0.0
		_burst_delays[i] = _random_burst_delay()
		var burst := _bursts[i]
		_burst_time_left[i] = burst.lifetime
		burst.visible = true
		burst.process_mode = Node.PROCESS_MODE_INHERIT
		burst.restart()
		_burst_gap_remaining = CAP_BURST_GAP

func _inside_buffer(camera: Camera3D) -> bool:
	var local_bounds := _idle_bounds
	for i in _bursts.size():
		if _burst_time_left[i] > 0.0:
			local_bounds = local_bounds.merge(_burst_bounds[i])
	var bounds := global_transform * local_bounds
	var center := bounds.get_center()
	var half_size := bounds.size * 0.5
	for plane in camera.get_frustum():
		var extent: float = plane.normal.abs().dot(half_size)
		if plane.distance_to(center) > extent + view_margin:
			return false
	return true

func _set_active(active: bool) -> void:
	if active == _active:
		return
	_active = active
	for emitter in _emitters:
		emitter.visible = active
		emitter.process_mode = Node.PROCESS_MODE_INHERIT if active else Node.PROCESS_MODE_DISABLED
		emitter.emitting = active
		if active:
			emitter.restart()
	if not active:
		for i in _bursts.size():
			_stop_burst(i)

func _stop_burst(index: int) -> void:
	var burst := _bursts[index]
	burst.emitting = false
	burst.visible = false
	burst.process_mode = Node.PROCESS_MODE_DISABLED
	_burst_time_left[index] = 0.0
