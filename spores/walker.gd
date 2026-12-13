extends CharacterBody3D

@export var walking_speed := 3.1
@export var running_speed := 6.6
@export var speed_by_depth := PackedFloat32Array([1.,.95,.85,.70,.50,.30])
@export_range(0.,.5,.01) var compacted_support_limit := .27
@export_range(.5,20.,.1) var sinking_response := 8.
@export var stamina_cost_per_meter := 2.5
@export_range(10.,93.,1.) var following_view_size := 21.
@export_group("Footsteps")
## Metres travelled between contacts. Walk waits longer in seconds than run
## because the pace is slower, so each figure is one cadence knob.
@export_range(.2,2.,.01) var walk_step_distance := .65
@export_range(.2,2.,.01) var run_step_distance := .91
@export_range(.5,2.,.01) var walk_pitch := 1.0
@export_range(.5,2.,.01) var run_pitch := 1.2
## How much of a recording one contact may play. Each file is a whole walk, so
## a step left running picks up that sample's tempo instead of ours.
@export_range(.05,1.,.01) var step_window := .3
@export_range(-40.,0.,.5) var step_volume_db := -11.0
## Spore powder muffles each footfall: the deeper the powder under her feet,
## the lower the step's low-pass cutoff. Bare rock leaves it open.
@export_range(.05,1.,.01) var muffle_full_depth := .5
@export_range(100.,4000.,10.) var muffled_cutoff_hz := 420.
@export_range(4000.,20000.,100.) var open_cutoff_hz := 16000.
## One take per pace. The slow recording carries the walk and the brisker one the
## run, so the timbre changes with the gait instead of only its tempo.
@export var walk_stream: AudioStream = preload("res://audio/sfx/slipper_walk.ogg")
@export var run_stream: AudioStream = preload("res://audio/sfx/slipper_steps.ogg")
## Start of each footfall in the walk take, read off its silence gaps.
@export var walk_step_starts := PackedFloat32Array([.99,2.25,3.58,5.37,7.3,11.47,12.81,16.85,18.84,20.76,25.76,27.78,29.02])
## Start of each footfall in the run take, read off its silence gaps.
@export var run_step_starts := PackedFloat32Array([.907,1.554,2.115,3.339,4.484,5.196,5.859,7.23,7.943])
const THRESHOLDS := [.05,.15,.30,.50,.80]
var field
var camera:Camera3D
var camera_home:Vector3
var original_size:float
var view_offset:Vector3
var overview := false
var stamina := 100.
var sinking_depth := 0.
## Loose spore powder at her feet (m) and how hard she is stirring it
## (0 still, 1 walking, 2 running); Survival turns these into spores breathed.
var powder_depth := 0.
var stirring := 0.
var speed_factor := 1.
var foot_distance := 0.
var alternate := false
var sound := AudioStreamPlayer3D.new()
var slipper := AudioStreamPlayer3D.new()
var sounds:Array[AudioStreamWAV] = []
## The footsteps' own bus: a low-pass whose cutoff follows the powder depth,
## feeding the Cave bus (reverb and echo).
const STEP_BUS := &"Footsteps"
var step_filter := AudioEffectLowPassFilter.new()
var slipper_time := 0.
var slipper_deadline := 0.
var hud := Label.new()
var drifting := CPUParticles3D.new()
var mote_mesh := QuadMesh.new()
@onready var figure:Node3D = $Figure
@onready var animations:AnimationPlayer = $"Figure/Female Character/AnimationPlayer"
const IDLE := &"idle"
const WALK := &"walk"
const LOOK_AROUND := &"looking side to side"
var idle_seconds := 0.
## Seconds left in a halt: she ignores movement input and turns to face
## `halt_facing`, e.g. stopping short at her first sight of a swarm.
var halt_time := 0.
var halt_facing := Vector3.ZERO
const JOG := &"relaxed_run"
# Gait timing, so switching between walk and run keeps the feet in step:
# strides per clip, and where in a stride (0..1) the left foot leads furthest.
const GAIT := {WALK: [2, 0.77], JOG: [2, 0.5]}
const GAIT_BLEND := .3
## Walk clip playback relative to matching the ground speed.
const WALK_ANIM_RATE := .8
var rng := RandomNumberGenerator.new()
var exhausted := false

@export_group("Cave lantern")
@export var has_lantern := false
@export_range(20.0, 1200.0, 1.0) var burn_seconds := 240.0
@export_range(2.0, 60.0, 1.0) var refill_seconds := 12.0
var fuel := 1.0
var lantern_on := true
## Before the survival loop, standing in a blue refuge light refilled the lantern
## for free. Fuel now comes from guano rendered at the hearth, so this is off.
@export var refuge_refills := false
## Optional box marking the lit dwelling interior, measured from its entrance.
@export var dwelling_visibility_zone: CollisionShape3D
var in_refuge := false
var lantern_radius := 4.0
var lantern_time := 0.0
var swarm_contact := false
@onready var lamp: OmniLight3D = $"Figure/Survey Lantern"

@onready var full_light_energy := lamp.light_energy
@onready var full_light_range := lamp.omni_range

func fuel_burn_rate() -> float:
	if fuel > 0.80:
		return 1.75
	if fuel > 0.60:
		return 1.40
	if fuel > 0.40:
		return 1.0
	return 0.75

const UNLIT_VISIBILITY_SCALE := 0.45

func in_dwelling() -> bool:
	if is_instance_valid(dwelling_visibility_zone) and dwelling_visibility_zone.shape is BoxShape3D:
		var box := dwelling_visibility_zone.shape as BoxShape3D
		var local_player := dwelling_visibility_zone.to_local(global_position)
		return AABB(-box.size * 0.5, box.size).has_point(local_player)
	return in_refuge


func visibility_scale() -> float:
	if is_instance_valid(dwelling_visibility_zone) and dwelling_visibility_zone.shape is BoxShape3D:
		if in_dwelling():
			return 1.0
	elif in_refuge:
		return 1.0
	if not has_lantern or not lantern_on:
		return UNLIT_VISIBILITY_SCALE
	# Open the fog gradually as the lantern gains fuel. The lantern's mode sets
	# how far the pool reaches: Dim 0.75, Normal 1.0, Bright 1.3.
	var mode := 1.0
	var survival := get_node_or_null(^"/root/Survival")
	if survival != null and survival.active:
		var r: float = survival.reach()
		mode = 0.5 + 0.5 * minf(r, 1.0) + 0.33 * maxf(r - 1.0, 0.0)
	return lerpf(UNLIT_VISIBILITY_SCALE, mode, smoothstep(0.0, 0.75, fuel))


func update_lantern(delta: float) -> void:
	in_refuge = false
	for source: OmniLight3D in get_tree().get_nodes_in_group(&"blue_refuge"):
		if source.is_visible_in_tree() and source.light_energy > 0.01 and global_position.distance_to(source.global_position) < source.omni_range:
			in_refuge = true
			break
	# With the survival loop running, the tank, burn rate and mode belong to it;
	# the lantern only reads them. Without it, the original self-contained
	# behaviour below still works.
	var survival := get_node_or_null(^"/root/Survival")
	var mode_reach := 1.0
	if survival != null and survival.active:
		survival.burn(delta)
		fuel = survival.fuel_fraction()
		lantern_on = survival.lantern_lit()
		mode_reach = survival.reach()
		if in_refuge and refuge_refills:
			survival.add_fuel(survival.TANK_ML * delta / refill_seconds)
	elif in_refuge and refuge_refills:
		fuel = minf(1.0, fuel + delta / refill_seconds)
	elif lantern_on:
		fuel = maxf(0.0, fuel - fuel_burn_rate() * delta / burn_seconds)
	lantern_time += delta
	var flame := smoothstep(0.0, 0.25, fuel) if lantern_on else 0.0
	var reserve := smoothstep(0.40, 0.55, fuel)
	var output := flame * lerpf(0.60, 1.0, reserve) * lerpf(0.75, 1.25, clampf(mode_reach - 0.5, 0.0, 1.0))
	var reach := flame * lerpf(0.65, 1.0, reserve) * mode_reach
	lamp.omni_range = maxf(0.01, full_light_range * reach)
	lantern_radius = 4.0 * reach
	lamp.visible = output > 0.001
	lamp.light_energy = full_light_energy * output * (0.96 + 0.025 * sin(lantern_time * 2.7) + 0.015 * sin(lantern_time * 5.3))


func start(layer) -> void:
	field=layer
	var rim := ShaderMaterial.new()
	rim.shader = preload("res://spores/walker_rim.gdshader")
	var silhouette := ShaderMaterial.new()
	silhouette.shader = preload("res://spores/walker_occluded.gdshader")
	rim.next_pass = silhouette
	for mesh: MeshInstance3D in figure.find_children("*", "MeshInstance3D", true, false):
		mesh.set_layer_mask_value(2, true)
		mesh.material_overlay = rim
	var inventory_screen := get_node_or_null(^"/root/Inventory")
	if inventory_screen != null:
		VaelmoraOutfit.follow(figure, inventory_screen.inventory)
	if has_lantern:
		var listener := AudioListener3D.new()
		figure.add_child(listener)
		listener.position.y = 1.45
		listener.make_current()
	rng.seed=9081
	camera=field.get_parent().get_node("Survey Camera")
	camera_home=camera.position
	original_size=camera.size
	# Keep the existing camera basis, projection, light and environment.
	view_offset=camera.transform.basis.z*80.
	var spawn:Marker3D = field.get_node("Walker Spawn")
	position = spawn.position
	position.y = field.sample(position).r + .12
	animations.play(IDLE)
	add_child(sound)
	sound.max_distance=110.
	sound.unit_size=65.
	add_child(slipper)
	sound.bus=make_step_bus()
	slipper.bus=STEP_BUS
	slipper.max_distance=110.
	slipper.unit_size=65.
	slipper.stream=walk_stream
	for i in 4: sounds.append(make_step(i))
	add_child(drifting)
	mote_mesh.size=Vector2(.1,.1)
	var mote_material:=ShaderMaterial.new()
	mote_material.shader=preload("res://spores/mote.gdshader")
	mote_mesh.material=mote_material
	configure_cloud(drifting)
	drifting.emission_shape=CPUParticles3D.EMISSION_SHAPE_BOX
	drifting.emission_box_extents=Vector3(5,1.9,5)
	drifting.amount=30
	drifting.lifetime=4.5
	# The shared cloud ramp is authored for footstep puffs; the ambient drift has
	# to survive at arm's length from the lantern, so it needs a longer, brighter
	# tail than a one-shot puff.
	var drift_ramp:=Gradient.new()
	drift_ramp.colors=PackedColorArray([Color(1,1,1,.85),Color(1,1,1,.3),Color(1,1,1,0)])
	drift_ramp.offsets=PackedFloat32Array([0.,.45,1.])
	drifting.color_ramp=drift_ramp
	drifting.position.y=1.5
	drifting.emitting=field.particle_intensity>0.
	var canvas:=CanvasLayer.new()
	add_child(canvas)
	canvas.add_child(hud)
	hud.position=Vector2(18,14)
	# Developer readout; the survival HUD is the player-facing one. F3 shows it.
	hud.visible=false
	hud.add_theme_constant_override("outline_size",4)
	camera.position=position+view_offset
	camera.size=following_view_size

func update_locomotion(speed:float, running:bool) -> void:
	var clip := IDLE
	var playback := 1.
	if speed>.08 and is_on_floor():
		clip = WALK
		var native_speed := 0.96
		idle_seconds = 0.
		if running:
			clip = JOG
			native_speed = 2.8
		playback = clampf(speed/native_speed,.55,2.)
		if not running:
			playback *= WALK_ANIM_RATE
	elif is_on_floor():
		idle_seconds += get_physics_process_delta_time()
		if idle_seconds >= 8.:
			clip = LOOK_AROUND
			if idle_seconds >= 8.+animations.get_animation(LOOK_AROUND).length:
				idle_seconds = 0.
	var from := animations.current_animation
	if from!=clip:
		var blend := GAIT_BLEND if GAIT.has(from) else .18
		if GAIT.has(from) and GAIT.has(clip):
			var stride:float = fposmod(animations.current_animation_position/animations.current_animation_length*GAIT[from][0]-GAIT[from][1],1.)
			animations.play(clip,blend)
			animations.seek(fposmod(stride+GAIT[clip][1],1.)/GAIT[clip][0]*animations.current_animation_length)
		else:
			animations.play(clip,blend)
	animations.speed_scale=playback

func movement_factor(depth:float) -> float:
	var index:=0
	while index<THRESHOLDS.size() and depth>=THRESHOLDS[index]:
		index+=1
	return speed_by_depth[mini(index,speed_by_depth.size()-1)] if not speed_by_depth.is_empty() else 1.

func _unhandled_key_input(event:InputEvent) -> void:
	if has_lantern and event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_L:
		var survival := get_node_or_null(^"/root/Survival")
		if survival != null and survival.active:
			survival.cycle_lantern()
		else:
			lantern_on = not lantern_on
		get_viewport().set_input_as_handled()
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F3:
		hud.visible = not hud.visible
	if event is InputEventKey and event.pressed and not event.echo and event.keycode==KEY_TAB:
		overview=not overview

func _physics_process(delta:float) -> void:
	if not field: return
	if has_lantern:
		update_lantern(delta)
	var input:=Input.get_vector("ui_left","ui_right","ui_up","ui_down")
	input+=Vector2(int(Input.is_physical_key_pressed(KEY_D))-int(Input.is_physical_key_pressed(KEY_A)),int(Input.is_physical_key_pressed(KEY_S))-int(Input.is_physical_key_pressed(KEY_W)))
	input=input.limit_length(1.)
	if halt_time>0.:
		halt_time-=delta
		input=Vector2.ZERO
		var look:=Vector2(halt_facing.x-global_position.x,halt_facing.z-global_position.z)
		if look.length()>.1:
			figure.rotation.y=lerp_angle(figure.rotation.y,atan2(-look.x,-look.y),1.-exp(-6.*delta))
	var forward:Vector3=-camera.global_basis.z
	forward.y=0.
	var direction:Vector3=camera.global_basis.x*input.x-forward.normalized()*input.y
	var cell:Color=field.sample(position)
	# Solid crags and other raised rocks hold the body above underlying deposits.
	var depth:=maxf(0.,cell.r+cell.g-position.y) if cell.a>.98 else 0.
	var pressure:float=minf(depth,field.track_strength(position))
	var compact:=clampf(cell.b+pressure/maxf(depth,.05)*.72,0.,1.)
	var loose:=maxf(0.,depth-pressure)
	var contact: MeshInstance3D = $"Contact Shadow"
	contact.position.y = maxf(0.0, cell.r + cell.g - pressure - position.y) + 0.045
	contact.visible = is_on_floor() and figure.visible
	if is_on_floor():
		var up := get_floor_normal()
		var right := up.cross(Vector3.BACK).normalized()
		contact.basis = Basis(right, up, right.cross(up))
	var support:=minf(compacted_support_limit,loose*compact)
	var smooth:=1.-exp(-sinking_response*delta)
	figure.position.y=lerpf(figure.position.y,support,smooth)
	# Extend the capsule upward with the supported figure; its base stays on rock.
	var collider:CollisionShape3D=$"Solid Ground Contact"
	if absf(collider.shape.height-(1.8+figure.position.y))>.003:
		collider.shape.height=1.8+figure.position.y
		collider.position.y=collider.shape.height*.5
	sinking_depth=maxf(0.,loose-figure.position.y)
	powder_depth=loose
	speed_factor=lerpf(speed_factor,movement_factor(loose),smooth)
	if stamina<1.: exhausted=true
	if stamina>15.: exhausted=false
	var running:=Input.is_physical_key_pressed(KEY_SHIFT) and not exhausted and input.length()>.05
	var speed:float=(running_speed if running else walking_speed)*speed_factor
	var survival := get_node_or_null(^"/root/Survival")
	if survival != null and survival.active:
		speed *= survival.move_factor()
	velocity.x=move_toward(velocity.x,direction.x*speed,18.*delta)
	velocity.z=move_toward(velocity.z,direction.z*speed,18.*delta)
	velocity.y=maxf(-24.,velocity.y-18.*delta)
	var previous:=position
	move_and_slide()
	var travel:=Vector2(position.x-previous.x,position.z-previous.z)
	var meters:=travel.length()
	var moving:=is_on_floor() and meters>.001
	stirring=(2. if running else 1.) if moving else 0.
	if moving:
		var heading:=travel.normalized()
		if halt_time<=0.:
			figure.rotation.y=lerp_angle(figure.rotation.y,atan2(-heading.x,-heading.y),smooth)


		foot_distance+=meters
		if running or sinking_depth>.15:
			stamina=clampf(stamina-meters*stamina_cost_per_meter*(sinking_depth+(.65 if running else 0.)),0.,100.)
		else:
			stamina=minf(100.,stamina+delta*2.)
		if foot_distance>=(run_step_distance if running else walk_step_distance):
			foot_distance=0.
			alternate=not alternate
			var side:=heading.orthogonal()*(.12 if alternate else -.12)
			var foot:=position+Vector3(side.x,0.,side.y)
			if loose>.014:
				var strength:=minf(loose*.84,depth*(1.-compact*.75))
				field.stamp(foot,heading,strength,running)
				puff(foot+Vector3.UP*loose,loose,running)
			muffle_step()
			if sinking_depth < 0.30:
				step_slipper(running)
			else:
				sound.stream = sounds[clampi(int(sinking_depth * 3.3), 0, 3)]
				sound.pitch_scale=rng.randf_range(.88,1.09)
				sound.volume_db=-13.-sinking_depth*3.
				sound.play()
	else:
		stamina=minf(100.,stamina+delta*7.)
	slipper_time+=delta
	# Wading keeps its own thud, so only the floor contact is sliced, and a step
	# that outlives the walk it belongs to is cut off rather than left to ring on.
	if slipper.playing and (not moving or slipper_time>=slipper_deadline):
		slipper.stop()
	var finishing_jog := input.is_zero_approx() and animations.current_animation == JOG
	update_locomotion(meters/maxf(delta,.001),running or finishing_jog)
	var target:=camera_home if overview else position+view_offset+Vector3.UP*.85
	camera.position=camera.position.lerp(target,1.-exp(-5.*delta))
	camera.size=lerpf(camera.size,original_size if overview else following_view_size,1.-exp(-4.*delta))
	hud.text="Spores  %d cm     Stamina  %d%%     Pace  %d%%" % [roundi(depth*100),roundi(stamina),roundi(speed_factor*100)]

	if has_lantern:
		var state := "Refilling" if in_refuge and refuge_refills and fuel < 0.999 else ("Refuge" if in_refuge else ("On" if lantern_on and fuel > 0.0 else "Off"))
		hud.text += "     Lantern  %d%%  ·  %s  [L]" % [roundi(fuel * 100.0), state]
		if swarm_contact:
			hud.text += "     Biting spores"

func configure_cloud(cloud:CPUParticles3D) -> void:
	cloud.mesh=mote_mesh
	cloud.local_coords=false
	cloud.direction=Vector3.UP
	cloud.spread=76.
	cloud.gravity=Vector3(.05,.07,0)
	cloud.initial_velocity_min=.08
	cloud.initial_velocity_max=.35
	cloud.scale_amount_min=.24
	cloud.scale_amount_max=1.2
	var fade:=Gradient.new()
	fade.colors=PackedColorArray([Color(1,1,1,.48),Color(1,1,1,0)])
	cloud.color_ramp=fade

func puff(at:Vector3,depth:float,running:bool) -> void:
	if field.particle_intensity<=0.: return
	var cloud:=CPUParticles3D.new()
	configure_cloud(cloud)
	cloud.amount=clampi(roundi((5.+11.*depth)*(1.65 if running else 1.)*field.particle_intensity),1,60)
	cloud.one_shot=true
	cloud.explosiveness=.92
	cloud.lifetime=.8
	field.add_child(cloud)
	cloud.global_position=at
	cloud.finished.connect(cloud.queue_free)
	cloud.restart()

## Stops her where she stands for `seconds`, turning her toward `facing`. She
## slows to a stop at her normal deceleration rather than freezing mid-stride.
func halt(seconds:float, facing:Vector3) -> void:
	halt_time=maxf(halt_time,seconds)
	halt_facing=facing

func make_step_bus() -> StringName:
	if AudioServer.get_bus_index(STEP_BUS) < 0:
		var index := AudioServer.bus_count
		AudioServer.add_bus(index)
		AudioServer.set_bus_name(index, STEP_BUS)
		AudioServer.set_bus_send(index, &"Cave")
		step_filter.cutoff_hz = open_cutoff_hz
		step_filter.resonance = .5
		AudioServer.add_bus_effect(index, step_filter)
	return STEP_BUS

func _exit_tree() -> void:
	var index := AudioServer.get_bus_index(STEP_BUS)
	if index > 0:
		AudioServer.remove_bus(index)

## Sets the footstep low-pass from the powder under her feet. The cutoff falls
## on a log scale, which is how the ear hears it: a dusting already takes the
## click off the slipper, deep powder leaves only a soft thump.
func muffle_step() -> void:
	var muffle := pow(clampf(powder_depth / muffle_full_depth, 0., 1.), .7)
	step_filter.cutoff_hz = open_cutoff_hz * pow(muffled_cutoff_hz / open_cutoff_hz, muffle)

func step_slipper(running:bool) -> void:
	# A footfall here is a slice of a longer recording: open on a different
	# contact each time and stop before the next one in the file, or the character
	# walks to the sample's own tempo instead of to its stride.
	var starts := run_step_starts if running else walk_step_starts
	slipper.stream = run_stream if running else walk_stream
	var start:=starts[rng.randi_range(0,starts.size()-1)]
	var pitch:=(run_pitch if running else walk_pitch)*rng.randf_range(.95,1.05)
	slipper.pitch_scale=pitch
	slipper.volume_db=step_volume_db-sinking_depth*3.
	slipper.play(start)
	slipper_deadline=slipper_time+step_window/maxf(pitch,.05)

func make_step(level:int) -> AudioStreamWAV:
	var rate:=16000
	var length:=int(rate*(.17+.026*level))
	var bytes:=PackedByteArray()
	bytes.resize(length*2)
	var low:=0.
	for i in length:
		var t:=float(i)/rate
		low=lerpf(low,rng.randf_range(-1.,1.),.17-.03*level)
		var envelope:=minf(1.,t/.012)*exp(-t*(26.-2.*level))*minf(1.,float(length-i)/100.)
		bytes.encode_s16(i*2,roundi((low+.14*sin(TAU*(86.-level*8.)*t))*envelope*23000.))
	var clip:=AudioStreamWAV.new()
	clip.format=AudioStreamWAV.FORMAT_16_BITS
	clip.mix_rate=rate
	clip.data=bytes
	return clip
