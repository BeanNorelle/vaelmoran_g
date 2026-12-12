extends CharacterBody3D

@export var notice_radius := 7.0
@export var sting_per_second := 12.0
## Health lost per second of contact while the survival loop runs.
@export var sting_health_per_second := 4.0
@onready var field = get_parent().get_node("Spore Field")
@onready var walker = field.get_node("Walker")
@onready var nest := global_position
var alarm := 0.0

func _ready() -> void:
	field.airborne_disturbance.connect(_on_disturbance)

func _on_disturbance(at: Vector3, radius: float) -> void:
	if global_position.distance_to(at) < radius:
		alarm = 4.0

func _physics_process(delta: float) -> void:
	alarm = maxf(0.0, alarm - delta)
	var target: Vector3 = walker.global_position + Vector3.UP
	var distance := global_position.distance_to(target)
	var ward := Vector3.ZERO
	for lamp: OmniLight3D in get_tree().get_nodes_in_group(&"blue_refuge"):
		if lamp.is_visible_in_tree() and lamp.light_energy > 0.01:
			ward += repel(lamp.global_position, lamp.omni_range + 0.75)
	ward += repel(target, walker.lantern_radius)
	# A heavy load is a loud one: each unit of noise widens how far it hears you.
	var survival := get_node_or_null(^"/root/Survival")
	var hearing := notice_radius
	if survival != null and survival.active:
		hearing *= 1.0 + survival.noise()
	var seek := distance < hearing or alarm > 0.0
	var goal := target if seek and not walker.in_refuge else nest
	var direction := global_position.direction_to(goal)
	if ward.length_squared() > 0.0001:
		direction = ward.normalized()
	velocity = direction * (2.2 if not ward.is_zero_approx() else 1.15)
	var ground: Color = field.sample(global_position)
	velocity.y = clampf((ground.r + 1.0 - global_position.y) * 2.5, -2.0, 2.0)
	move_and_slide()
	walker.swarm_contact = distance < 1.0 and ward.is_zero_approx() and not walker.in_refuge
	if walker.swarm_contact:
		walker.stamina = maxf(0.0, walker.stamina - sting_per_second * delta)
		if survival != null and survival.active:
			survival.damage(sting_health_per_second * delta, "swarm")

func repel(point: Vector3, radius: float) -> Vector3:
	var away := global_position - point
	away.y = 0.0
	var distance := away.length()
	if distance >= radius:
		return Vector3.ZERO
	if distance < 0.01:
		return Vector3.RIGHT
	return away / distance * (1.0 - distance / radius)
