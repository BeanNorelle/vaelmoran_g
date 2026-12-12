extends Node3D
class_name VaelmoraGuanoSwarm

# Guano swarm: a territorial environmental threat, not an enemy to defeat.
# The whole swarm is ONE entity. This node is its controller; the insects are
# GPU particles (three model variants) placed by swarm_particles.gdshader around
# a moving centre. Disturbing the pile is what sets it off.
#
# Agitation (0-100%) is the swarm's temper. Gathering raises it (by pace and
# deposit quality), footsteps near the pile raise it a little, and it settles
# a few seconds after you stop.
#
#   DORMANT  -> ALERT      player within hearing, or the pile is stirred
#   ALERT    -> AGITATED   agitation reaches 50%
#   AGITATED -> ATTACK     agitation hits 100%, after the wind-up
#   ATTACK   -> PURSUIT    player runs out of the territory
#   ATTACK/PURSUIT -> RETURN  past max pursuit, the dwelling's light, or a
#                             passage too narrow to follow (group "swarm_break")
#   stirred  -> DISTRACTED a Violet Cap lands nearby: 15 s on the bait
#   RETURN   -> DORMANT    back on the pile and settled
#
# Damage rises the longer you stay engulfed (EXPOSURE_BANDS). A Bright lantern
# repels the swarm for 3 s, then less each time, until it has gone dormant.

signal state_changed(state: int)

enum State { DORMANT, ALERT, AGITATED, ATTACK, PURSUIT, RETURN, DISTRACTED }
const STATE_NAME := ["Dormant", "Alert", "Agitated", "Attack", "Pursuit", "Return", "Distracted"]

# Provisional tuning.
## [engulfed for less than N seconds, percent of max health per second]
const EXPOSURE_BANDS := [[2.0, 2.0], [5.0, 5.0], [8.0, 10.0], [INF, 15.0]]
## Exposure seconds lost per second out of contact.
const EXPOSURE_RECOVERY := 1.5
const AGITATED_AT := 50.0
## Scales everything that stirs a swarm (gathering and footsteps). Settling
## is unaffected.
const AGITATION_RATE := 1.35
## Agitation per second while moving right by the pile; it fades to nothing
## at the edge of hearing, so passing a neighbouring roost costs little.
const WALK_AGITATION := 1.5
const RUN_AGITATION := 6.0
const SETTLE_PER_SECOND := 4.0
## Seconds each successive Bright repel lasts; then the swarm has adapted.
const BRIGHT_REPEL := [3.0, 1.8, 0.9]
const REPEL_GAP := 1.0
const REPEL_DISTANCE := 3.0
const LURE_REACH := 14.0

const P := preload("res://ui/inventory/inventory_palette.gd")
const PARTICLES := preload("res://survival/swarm/swarm_particles.gdshader")
const INSECT := preload("res://survival/swarm/swarm_insect.gdshader")
const INSECT_SILHOUETTE := preload("res://survival/swarm/swarm_insect_silhouette.gdshader")
const BUZZ := preload("res://audio/sfx/swarm_buzz.mp3")
## Low-pass cutoff (Hz) on the swarm's own bus, by state. A settled swarm hums
## muffled inside its pile; an attacking one is right at your ear.
const BUZZ_CUTOFF := [900.0, 1800.0, 4500.0, 9500.0, 8000.0, 3000.0, 6000.0]

@export_group("Behaviour (proposed values)")
## Hearing range around the pile (8 m, doubled from the 4 m in the design).
@export var detection_radius := 8.0
@export var attack_windup := 1.5
## Multiplies agitation gained; set from deposit quality.
@export var aggression := 1.0
## Multiplies exposure damage; smaller colonies sting less.
@export var damage_scale := 1.0
## Multiplies max pursuit distance.
@export var pursuit_reach := 1.0
@export var attack_radius := 1.5
@export var pursuit_speed := 3.5
@export var max_pursuit_distance := 15.0
@export var return_speed := 2.4
## Seconds without hearing the player before an alert swarm settles.
@export var calm_down := 4.0
## Running and heavy loads are heard further away.
@export var running_hearing_bonus := 0.5
@export_group("Look")
## Real insects are 2-5 cm; at the isometric camera they would be sub-pixel,
## so they are drawn roughly three times life size.
@export var insect_scale := 0.2
@export var workers := 90
@export var carriers := 24
@export var gorged := 14

var deposit: Node3D
var walker: Node3D
var survival: Node
var state := State.DORMANT

var _systems: Array[GPUParticles3D] = []
var _materials: Array[ShaderMaterial] = []
var _light: OmniLight3D
var _buzz: AudioStreamPlayer3D
var _center := Vector3.ZERO
var _home := Vector3.ZERO
var _pile_center := Vector3.ZERO
var _pile_radius := 1.5
var _pile_height := 0.6
var _quiet := 0.0
var _windup := 0.0
## 0-100. At 100 the swarm attacks.
var agitation := 0.0
## Seconds engulfed, recovering when out of contact.
var exposure := 0.0
## True while this swarm is engulfing and stinging the walker. The survival
## loop combines all swarms into the walker's swarm_contact.
var stinging := false
var _since_stir := 99.0
var _bright_uses := 0
var _repel_left := 0.0
var _repel_gap := 0.0
var _lure_at := Vector3.ZERO
var _lure_left := 0.0
# Smoothed look parameters.
var _airborne := 0.08
var _spread := 1.2
var _erratic := 0.2
var _speed := 0.8
var _glow := 0.6
var _ratio := 0.7

var _lowpass: AudioEffectLowPassFilter
var _bus_name := ""
var _pitch_base := 1.0
var _cutoff := 900.0


func setup(pile: Node3D, player: Node3D) -> void:
	deposit = pile
	walker = player


func _ready() -> void:
	survival = get_node("/root/Survival")
	top_level = true
	global_position = deposit.global_position
	_measure_pile()
	_home = _pile_center + Vector3(0, _pile_height + 0.7, 0)
	_center = _home
	var seed_value := float(get_instance_id() % 997)
	_add_system(VaelmoraInsectMesh.Kind.WORKER, workers, Color(0.16, 0.15, 0.14), seed_value)
	_add_system(VaelmoraInsectMesh.Kind.CARRYING, carriers, Color(0.34, 0.27, 0.19), seed_value + 31.0)
	_add_system(VaelmoraInsectMesh.Kind.GORGED, gorged, Color(0.19, 0.16, 0.14), seed_value + 67.0)

	_light = OmniLight3D.new()
	_light.light_color = Color(1.0, 0.64, 0.3)
	_light.omni_range = 3.0
	_light.light_energy = 0.0
	_light.shadow_enabled = false
	add_child(_light)
	_build_shadow()

	_buzz = AudioStreamPlayer3D.new()
	_buzz.stream = BUZZ
	_buzz.unit_size = 6.0
	_buzz.max_distance = 28.0
	_buzz.volume_db = -40.0
	# Cavern air: distance takes the top off the buzz before it fades.
	_buzz.attenuation_filter_cutoff_hz = 2600.0
	_buzz.attenuation_filter_db = -18.0
	_buzz.bus = _make_bus()
	add_child(_buzz)
	# Each swarm sits at its own pitch and point in the recording, so two
	# colonies never phase against each other.
	var rng := RandomNumberGenerator.new()
	rng.seed = get_instance_id()
	_pitch_base = rng.randf_range(0.93, 1.06)
	_buzz.play(rng.randf_range(4.0, BUZZ.get_length() - 2.0))

	survival.guano_taken.connect(_on_guano_taken)
	var field := walker.get("field") as Node
	if field != null and field.has_signal("airborne_disturbance"):
		field.connect("airborne_disturbance", _on_disturbance)


# Pile footprint and height from the deposit's meshes, in this node's space.
func _measure_pile() -> void:
	var box := AABB()
	var first := true
	for child in deposit.find_children("*", "MeshInstance3D", true, false):
		var mesh := child as MeshInstance3D
		var b := mesh.global_transform * mesh.get_aabb()
		box = b if first else box.merge(b)
		first = false
	if first:
		return
	var o := global_position
	_pile_center = Vector3(box.get_center().x - o.x, box.position.y - o.y, box.get_center().z - o.z)
	_pile_radius = clampf(minf(box.size.x, box.size.z) * 0.42, 0.6, 3.5)
	_pile_height = clampf(box.size.y * 0.85, 0.2, 2.5)


func _add_system(variant: int, count: int, body: Color, seed_value: float) -> void:
	if count <= 0:
		return
	var mat := ShaderMaterial.new()
	mat.shader = PARTICLES
	mat.set_shader_parameter("seed", seed_value)
	mat.set_shader_parameter("insect_scale", insect_scale * (1.15 if variant == VaelmoraInsectMesh.Kind.GORGED else 1.0))
	var draw := ShaderMaterial.new()
	draw.shader = INSECT
	draw.set_shader_parameter("body_color", body)
	if variant == VaelmoraInsectMesh.Kind.CARRYING:
		draw.set_shader_parameter("glow_energy", 1.8)
	elif variant == VaelmoraInsectMesh.Kind.GORGED:
		draw.set_shader_parameter("glow_energy", 4.0)
	# Behind a prop the insects show through as crimson marks.
	var silhouette := ShaderMaterial.new()
	silhouette.shader = INSECT_SILHOUETTE
	draw.next_pass = silhouette
	var mesh := VaelmoraInsectMesh.build(variant)
	mesh.surface_set_material(0, draw)
	var p := GPUParticles3D.new()
	p.amount = count
	p.lifetime = 600.0
	p.explosiveness = 1.0
	p.local_coords = true
	p.process_material = mat
	p.draw_pass_1 = mesh
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-30, -8, -30), Vector3(60, 24, 60))
	add_child(p)
	_systems.append(p)
	_materials.append(mat)


# ------------------------------------------------------------------ events

func _on_guano_taken(pile: Node3D, amount: float) -> void:
	if pile != deposit:
		return
	var before := agitation
	agitation = minf(100.0, agitation + amount * aggression * AGITATION_RATE)
	_since_stir = 0.0
	if state in [State.DORMANT, State.ALERT, State.RETURN] and agitation >= AGITATED_AT:
		_enter(State.AGITATED)
	elif state == State.DORMANT:
		_enter(State.ALERT)
	if before < 1.0 and agitation > 0.0:
		survival.say("The pile stirs. Something amber lifts from it.", P.AMBER)


func _on_disturbance(at: Vector3, radius: float) -> void:
	if state == State.DORMANT and (_home + global_position).distance_to(at) < radius + detection_radius * 0.5:
		_enter(State.ALERT)


## A thrown Violet Cap. Swarms that are stirred and in reach go to it.
func lure(at: Vector3, seconds: float) -> bool:
	if state == State.DORMANT or state == State.RETURN:
		return false
	if (global_position + _center).distance_to(at) > LURE_REACH:
		return false
	_lure_at = at - global_position
	_lure_left = seconds
	_enter(State.DISTRACTED)
	return true


func _enter(next: State) -> void:
	if next == state:
		return
	state = next
	_windup = 0.0
	_quiet = 0.0
	state_changed.emit(state)
	match state:
		State.DORMANT:
			_bright_uses = 0
			_repel_left = 0.0
		State.ATTACK:
			survival.say("The swarm descends.", P.MUTED_CRIMSON)
		State.DISTRACTED:
			walker.set("swarm_contact", false)
			survival.say("The swarm peels away after the violet scent.", P.BIO_TEAL)
		State.RETURN:
			walker.set("swarm_contact", false)
			agitation = minf(agitation, 60.0)


## Swarm damage per second (percent of max health) after `seconds` engulfed.
static func exposure_rate(seconds: float) -> float:
	for band in EXPOSURE_BANDS:
		if seconds < band[0]:
			return band[1]
	return EXPOSURE_BANDS[-1][1]


# --------------------------------------------------------------- per frame

func _process(delta: float) -> void:
	if walker == null or survival == null or not survival.active:
		return
	var player := walker.global_position + Vector3.UP * 1.0
	var player_local := player - global_position
	var home_world := global_position + _home
	var from_pile := Vector2(player.x - home_world.x, player.z - home_world.z).length()
	var hearing: float = detection_radius * (1.0 + survival.noise())
	var speed_now := (walker.get("velocity") as Vector3).length() if walker.get("velocity") != null else 0.0
	var running := speed_now > 2.4
	var moving := speed_now > 0.3
	if running:
		hearing *= 1.0 + running_hearing_bonus
	var in_range := from_pile < hearing
	var warded := _warded()
	var bright: bool = survival.lantern == 3 and survival.lantern_lit()
	_since_stir += delta

	# Agitation: footsteps near the pile stir it, quiet lets it settle.
	if state in [State.ALERT, State.AGITATED] and in_range and moving:
		var nearness := clampf(1.0 - from_pile / hearing, 0.0, 1.0)
		agitation += (RUN_AGITATION if running else WALK_AGITATION) * nearness * 2.0 * (1.0 + survival.noise()) * aggression * AGITATION_RATE * delta
	elif _since_stir > 3.0 and state != State.ATTACK and state != State.PURSUIT:
		agitation -= SETTLE_PER_SECOND * delta
	agitation = clampf(agitation, 0.0, 100.0)

	match state:
		State.DORMANT:
			if in_range or agitation > 0.0:
				_enter(State.ALERT)
		State.ALERT:
			if agitation >= AGITATED_AT:
				_enter(State.AGITATED)
			_quiet = 0.0 if in_range else _quiet + delta
			if _quiet > calm_down and agitation <= 0.0:
				_enter(State.DORMANT)
		State.AGITATED:
			if agitation >= 100.0 and not warded:
				_windup += delta
				if _windup >= attack_windup:
					_enter(State.ATTACK)
			elif agitation < AGITATED_AT - 10.0:
				_enter(State.ALERT)
		State.ATTACK, State.PURSUIT:
			if warded or from_pile > max_pursuit_distance * pursuit_reach or _in_narrow_passage():
				if _in_narrow_passage():
					survival.say("The passage is too tight. The swarm loses you.", P.BIO_TEAL)
				_enter(State.RETURN)
			elif state == State.ATTACK and from_pile > hearing + 1.5:
				_enter(State.PURSUIT)
			elif state == State.PURSUIT and from_pile < hearing:
				_enter(State.ATTACK)
		State.DISTRACTED:
			_lure_left -= delta
			if _lure_left <= 0.0:
				agitation = minf(agitation, 70.0)
				_enter(State.AGITATED if in_range else State.RETURN)
		State.RETURN:
			if _center.distance_to(_home) < 0.4:
				_enter(State.ALERT if in_range or agitation > 0.0 else State.DORMANT)

	# Bright light repels an attacking swarm for a few seconds at a time, each
	# time for less, until the swarm has settled on its pile again.
	var engaged := state in [State.ATTACK, State.PURSUIT]
	if _repel_left > 0.0:
		_repel_left -= delta
		if _repel_left <= 0.0:
			_repel_gap = REPEL_GAP
			if bright and engaged:
				survival.say("The swarm pushes back into the glare." if _bright_uses < BRIGHT_REPEL.size() else "The swarm no longer fears the light.", P.MUTED_CRIMSON)
	elif bright and engaged:
		_repel_gap -= delta
		if _repel_gap <= 0.0 and _bright_uses < BRIGHT_REPEL.size():
			_repel_left = BRIGHT_REPEL[_bright_uses]
			_bright_uses += 1
			if _bright_uses == 1:
				survival.say("The swarm recoils from the glare.", P.AMBER)
	var repelled := _repel_left > 0.0 and bright

	# Where the swarm's centre wants to be.
	var target := _home
	var move_speed := 1.5
	match state:
		State.ALERT:
			target = _home + Vector3(0, 0.3, 0)
		State.AGITATED:
			target = _home.lerp(player_local, 0.15 + 0.2 * agitation / 100.0) + Vector3(0, 0.4 + agitation / 200.0, 0)
		State.ATTACK, State.PURSUIT:
			target = player_local
			move_speed = pursuit_speed
			if repelled:
				var away := (_center - player_local)
				away.y = 0.0
				if away.length() < 0.01:
					away = Vector3.RIGHT
				target = player_local + away.normalized() * REPEL_DISTANCE + Vector3(0, 0.4, 0)
				move_speed = pursuit_speed * 1.4
		State.DISTRACTED:
			target = _lure_at + Vector3(0, 0.5, 0)
			move_speed = pursuit_speed
		State.RETURN:
			move_speed = return_speed
	_center = _center.move_toward(target, move_speed * delta)

	# Damage climbs the longer the walker stays engulfed, and eases off again
	# once she breaks contact.
	var contact := engaged and not repelled and _center.distance_to(player_local) < attack_radius
	if contact:
		exposure += delta
		var pct: float = exposure_rate(exposure) * damage_scale * (1.0 - survival.swarm_ward())
		survival.damage(survival.max_health * pct / 100.0 * delta, "swarm")
	else:
		exposure = maxf(0.0, exposure - EXPOSURE_RECOVERY * delta)
	stinging = contact

	_update_look(delta)


func _warded() -> bool:
	if walker.has_method("in_dwelling") and walker.call("in_dwelling"):
		return true
	return bool(walker.get("in_refuge"))


## Areas in the "swarm_break" group mark passages too tight for a swarm to follow.
func _in_narrow_passage() -> bool:
	for area in get_tree().get_nodes_in_group(&"swarm_break"):
		if area is Area3D and (area as Area3D).overlaps_body(walker):
			return true
	return false


# ------------------------------------------------------------------ shadow

# A soft dark pool under the airborne cloud. At play zoom the single insects are
# a few pixels each; the pool is what tells you how big the swarm is and where.
var _shadow: MeshInstance3D
var _shadow_mat: ShaderMaterial
var _shadow_alpha := 0.0


func _build_shadow() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(2, 2)
	quad.orientation = PlaneMesh.FACE_Y
	var sh := Shader.new()
	sh.code = """shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
uniform float alpha = 0.0;
void fragment() {
	float r = length(UV * 2.0 - 1.0);
	float n = 0.85 + 0.15 * sin(atan(UV.y - 0.5, UV.x - 0.5) * 7.0 + TIME * 3.0);
	ALBEDO = vec3(0.02, 0.025, 0.03);
	ALPHA = alpha * (1.0 - smoothstep(0.25 * n, 1.0 * n, r));
}
"""
	_shadow_mat = ShaderMaterial.new()
	_shadow_mat.shader = sh
	_shadow = MeshInstance3D.new()
	_shadow.mesh = quad
	_shadow.material_override = _shadow_mat
	_shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_shadow)


func _update_shadow(k: float) -> void:
	var from := global_transform * _center
	var query := PhysicsRayQueryParameters3D.create(from + Vector3.UP * 2.0, from + Vector3.DOWN * 8.0)
	if walker is CollisionObject3D:
		query.exclude = [(walker as CollisionObject3D).get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var ground_y: float = (hit.position.y if not hit.is_empty() else from.y - 1.0) + 0.06
	_shadow.global_position = Vector3(from.x, ground_y, from.z)
	var size := 0.8 + _spread * 1.1
	_shadow.scale = Vector3(size, 1.0, size)
	_shadow_alpha = lerpf(_shadow_alpha, 0.55 * smoothstep(0.1, 0.6, _airborne), k)
	_shadow_mat.set_shader_parameter("alpha", _shadow_alpha)


# ------------------------------------------------------------------ look

func _update_look(delta: float) -> void:
	# airborne, spread, erratic, speed, glow, visible fraction, buzz dB, pitch
	var look: Array = [
		[0.06, 1.2, 0.2, 0.7, 0.9, 0.75, -28.0, 0.9],    # dormant (muffled by the low-pass)
		[0.42, 1.9, 0.9, 1.1, 0.8, 0.85, -22.0, 1.0],    # alert
		[0.85, 2.3, 1.5, 1.6, 1.1, 1.0, -13.0, 1.12],    # agitated
		[1.0, 0.95, 1.2, 2.4, 1.35, 1.0, -10.0, 1.22],   # attack
		[1.0, 1.4, 1.0, 2.0, 1.2, 1.0, -12.0, 1.18],     # pursuit
		[0.9, 1.7, 0.6, 1.2, 0.8, 1.0, -18.0, 1.0],      # return
		[0.95, 1.1, 1.3, 1.8, 1.0, 1.0, -14.0, 1.1],     # distracted
	][state]
	# A stirred swarm lifts higher and gets louder as its temper rises.
	if state == State.ALERT or state == State.AGITATED:
		var a := agitation / 100.0
		look = look.duplicate()
		look[0] = maxf(look[0], lerpf(0.1, 0.95, a))
		look[6] = lerpf(look[6], -9.0, a)
	var k := 1.0 - exp(-2.5 * delta)
	_airborne = lerpf(_airborne, look[0], 1.0 - exp(-1.2 * delta))
	_spread = lerpf(_spread, look[1], k)
	_erratic = lerpf(_erratic, look[2], k)
	_speed = lerpf(_speed, look[3], k)
	_glow = lerpf(_glow, look[4], k)
	_ratio = lerpf(_ratio, look[5], k)
	for i in _materials.size():
		var m := _materials[i]
		m.set_shader_parameter("center", _center)
		m.set_shader_parameter("pile_center", _pile_center)
		m.set_shader_parameter("pile_radius", _pile_radius)
		m.set_shader_parameter("pile_height", _pile_height)
		m.set_shader_parameter("airborne", _airborne)
		m.set_shader_parameter("spread", _spread)
		m.set_shader_parameter("erratic", _erratic)
		m.set_shader_parameter("speed", _speed)
		m.set_shader_parameter("glow", _glow)
		_systems[i].amount_ratio = _ratio
	_light.position = _center
	_light.light_energy = lerpf(_light.light_energy, 0.08 + _airborne * 0.35 * _glow, k)
	_light.omni_range = 1.5 + _spread * 1.1
	_buzz.position = _center
	_update_shadow(k)
	_buzz.volume_db = lerpf(_buzz.volume_db, look[6], k)
	# The recording is a real swarm, so pitch moves less than the old synth did.
	_buzz.pitch_scale = lerpf(_buzz.pitch_scale, _pitch_base * lerpf(1.0, look[7], 0.55), k)
	var cutoff: float = BUZZ_CUTOFF[state]
	if state == State.ALERT or state == State.AGITATED:
		cutoff = lerpf(cutoff, 6500.0, agitation / 100.0)
	_cutoff = exp(lerpf(log(_cutoff), log(cutoff), k))
	if _lowpass != null:
		_lowpass.cutoff_hz = _cutoff


# A seamless two-second loop of detuned wingbeats with a slow flutter. Every
# frequency is a multiple of 0.5 Hz, so the loop point lands on a whole cycle.


# ------------------------------------------------------------------ audio

## A bus of this swarm's own, feeding the shared Cave bus (reverb and echo).
## High-pass clears field-recording rumble; the low-pass follows its temper.
func _make_bus() -> StringName:
	_bus_name = "Swarm %d" % get_instance_id()
	var index := AudioServer.bus_count
	AudioServer.add_bus(index)
	AudioServer.set_bus_name(index, _bus_name)
	AudioServer.set_bus_send(index, &"Cave" if AudioServer.get_bus_index(&"Cave") >= 0 else &"Master")
	var highpass := AudioEffectHighPassFilter.new()
	highpass.cutoff_hz = 140.0
	AudioServer.add_bus_effect(index, highpass)
	_lowpass = AudioEffectLowPassFilter.new()
	_lowpass.cutoff_hz = _cutoff
	_lowpass.resonance = 0.6
	AudioServer.add_bus_effect(index, _lowpass)
	return StringName(_bus_name)


func _exit_tree() -> void:
	var index := AudioServer.get_bus_index(_bus_name)
	if _bus_name != "" and index > 0:
		AudioServer.remove_bus(index)
