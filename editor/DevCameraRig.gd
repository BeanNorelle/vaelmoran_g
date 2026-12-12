extends Node3D
class_name VaelmoraDevCamera

# Independent construction camera. On entry it borrows the level's Survey Camera
# orientation so authoring happens at the player's isometric angle, then pans,
# orbits and zooms free of the walker. Returning to gameplay restores the
# original projection, size and transform untouched.
signal camera_changed(camera: Camera3D)

enum View { ISOMETRIC, TOP_DOWN, FRONT, FREE }

const ZOOM_SMOOTHING := 12.0
const TURN_SMOOTHING := 9.0
const ORBIT_DEGREES_PER_SECOND := 70.0

@export var distance := 80.0
@export var zoom_min := 4.0
@export var zoom_max := 260.0
@export var pan_speed_factor := 0.45
@export var orbit_sensitivity := 0.0045
@export var pitch_limit := Vector2(deg_to_rad(-89.0), deg_to_rad(6.0))

var camera: Camera3D
var pivot := Vector3.ZERO
var yaw := 0.0
var pitch := deg_to_rad(-30.0)
var target_yaw := 0.0
var target_pitch := deg_to_rad(-30.0)
var view_size := 93.0
var target_size := 93.0
var view: View = View.ISOMETRIC
var bounds := Rect2(-60, -60, 120, 120)
var active := false
var perspective := false

var source: Camera3D
var saved_state := {}
var dragging := false


func _ready() -> void:
	camera = Camera3D.new()
	camera.name = "Construction Camera"
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.near = 0.05
	camera.far = 1200.0
	add_child(camera)
	set_process(false)
	set_process_unhandled_key_input(false)
	set_process_unhandled_input(false)


func enter(anchor: Vector3, from: Camera3D, keep_angle := true) -> void:
	source = from
	if from:
		saved_state = {
			"transform": from.transform, "projection": from.projection,
			"size": from.size, "far": from.far, "near": from.near, "current": from.current,
		}
		_read_angles(from.global_basis)
		target_size = from.size if from.projection == Camera3D.PROJECTION_ORTHOGONAL else 40.0
	else:
		_read_angles(Basis.IDENTITY)
		target_size = 60.0
	if not keep_angle:
		target_yaw = deg_to_rad(45.0)
		target_pitch = deg_to_rad(-35.264)
	pivot = anchor
	yaw = target_yaw
	pitch = target_pitch
	view_size = target_size
	active = true
	_apply.call_deferred()
	make_current()
	set_process(true)
	set_process_unhandled_key_input(true)
	set_process_unhandled_input(true)


func exit() -> void:
	active = false
	dragging = false
	set_process(false)
	set_process_unhandled_key_input(false)
	set_process_unhandled_input(false)
	if Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


func restore_source() -> void:
	exit()
	if source == null or not is_instance_valid(source) or saved_state.is_empty():
		return
	source.projection = saved_state["projection"]
	source.size = saved_state["size"]
	source.far = saved_state["far"]
	source.near = saved_state["near"]
	source.transform = saved_state["transform"]
	source.current = saved_state["current"]
	camera_changed.emit(source)


func make_current() -> void:
	camera.make_current()
	camera_changed.emit(camera)


func basis() -> Basis:
	return Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)


func ground_point() -> Vector3:
	return pivot


func focus(point: Vector3, size := -1.0) -> void:
	pivot = point
	if size > 0.0:
		zoom_to(size)


func zoom_to(size: float) -> void:
	target_size = clampf(size, zoom_min, zoom_max)


func set_view(next: View) -> void:
	view = next
	match next:
		View.TOP_DOWN:
			target_pitch = deg_to_rad(-89.0)
		View.FRONT:
			target_pitch = 0.0
			target_yaw = 0.0
		View.ISOMETRIC:
			if source and is_instance_valid(source):
				_read_angles(source.global_basis)
			else:
				target_yaw = yaw
				target_pitch = pitch
		View.FREE:
			pass
	orientation_update()


func orientation_update() -> void:
	target_pitch = clampf(target_pitch, pitch_limit.x, pitch_limit.y)


func orbit(delta_yaw: float, delta_pitch := 0.0) -> void:
	target_yaw += delta_yaw
	target_pitch += delta_pitch
	view = View.FREE
	orientation_update()


func toggle_projection() -> void:
	perspective = not perspective
	camera.projection = Camera3D.PROJECTION_PERSPECTIVE if perspective else Camera3D.PROJECTION_ORTHOGONAL
	camera_changed.emit(camera)


func _read_angles(from: Basis) -> void:
	var forward := -from.z
	target_pitch = asin(clampf(forward.y, -1.0, 1.0))
	target_yaw = atan2(-forward.x, -forward.z) if Vector2(forward.x, forward.z).length_squared() > 0.0004 else target_yaw
	orientation_update()


func _apply() -> void:
	var frame := basis()
	camera.size = view_size
	camera.transform = Transform3D(frame, pivot + frame.z * distance)


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_T:
				set_view(View.TOP_DOWN if view != View.TOP_DOWN else View.ISOMETRIC)
			KEY_N:
				set_view(View.FRONT)
			KEY_Y:
				toggle_projection()


func _unhandled_input(event: InputEvent) -> void:
	if not active:
		return
	if event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				if event.pressed:
					target_size = clampf(target_size * exp(-0.14), zoom_min, zoom_max)
			MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed:
					target_size = clampf(target_size * exp(0.14), zoom_min, zoom_max)
			MOUSE_BUTTON_MIDDLE:
				dragging = event.pressed
				get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and dragging:
		orbit(-event.relative.x * orbit_sensitivity, -event.relative.y * orbit_sensitivity)
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	# Deliberately not Input.get_vector on the ui_* actions: the arrow keys belong to
	# selection nudging while the rig is live, and the ui_* actions move menus.
	var input := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_D):
		input.x = float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A))
	if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_S):
		input.y = float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))
	if Input.is_physical_key_pressed(KEY_Q):
		orbit(-deg_to_rad(ORBIT_DEGREES_PER_SECOND) * delta)
	if Input.is_physical_key_pressed(KEY_E):
		orbit(deg_to_rad(ORBIT_DEGREES_PER_SECOND) * delta)
	if Input.is_physical_key_pressed(KEY_SHIFT):
		input *= 2.6
	if input.length_squared() > 0.0001:
		pan(input, delta)
	yaw = lerp_angle(yaw, target_yaw, 1.0 - exp(-TURN_SMOOTHING * delta))
	pitch = lerpf(pitch, target_pitch, 1.0 - exp(-TURN_SMOOTHING * delta))
	view_size = lerpf(view_size, target_size, 1.0 - exp(-ZOOM_SMOOTHING * delta))
	_apply()


func settle_onto_ground(height: float, delta: float) -> void:
	pivot.y = lerpf(pivot.y, height, 1.0 - exp(-3.5 * delta))


func pan(input: Vector2, delta: float) -> void:
	var frame := basis()
	var right := Vector3(frame.x.x, 0.0, frame.x.z)
	var forward := Vector3(-frame.z.x, 0.0, -frame.z.z)
	right = right.normalized() if right.length_squared() > 0.001 else Vector3.RIGHT
	forward = forward.normalized() if forward.length_squared() > 0.001 else Vector3(0, 0, -1)
	var reach := view_size * pan_speed_factor
	var next := pivot + (right * input.x - forward * input.y) * reach * delta
	next.x = clampf(next.x, bounds.position.x - 24.0, bounds.end.x + 24.0)
	next.z = clampf(next.z, bounds.position.y - 24.0, bounds.end.y + 24.0)
	pivot = Vector3(next.x, pivot.y, next.z)
