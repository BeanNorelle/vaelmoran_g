extends Node
class_name VaelmoraSurvivalLoop

# Level side of the core survival loop. Placed once in a level; turns props that
# are already there into the loop's stations:
#   guano mounds      -> deposits you gather from (hold E; +Ctrl careful,
#                        +Shift rushed), each with a quality
#   mushroom beds     -> cultivation (E: Cremini, F: fibrous fungi, V: Violet Cap)
#   the hearth        -> renders guano into lantern fuel (E)
#   a carcass         -> a source of chitin (E)
#   wild Cremini      -> patches to pick (E), in the "wild_cremini" group; the
#                        first pick gives a living culture, and only then do the
#                        beds take Cremini
# Anywhere: G drops carried guano, B throws a Violet Cap to lure swarms off.
# Dropped loads (and everything gathered, on collapse) become caches to recover.
# It also places a guano swarm on guarded deposits, runs the HUD and handles collapse.
# Numbers it shares with the rest of the game live in survival.gd.

const P := preload("res://ui/inventory/inventory_palette.gd")
const HUD := preload("res://survival/survival_hud.gd")
const SaveGame := preload("res://survival/save_game.gd")
## The walker's first words, spoken once, the first time she steps off the
## dwelling platform.
const FIRST_WORDS := preload("res://audio/voice/whole_world_beyond_these_walls.mp3")
## This recording is ~5 dB quieter than the line it replaced; this levels it.
const FIRST_WORDS_GAIN_DB := 5.0
## The recording goes on to "I know it." (3.7-4.4 s); it is cut in the pause
## before that, after "...beyond these walls." (0.3-2.7 s).
const FIRST_WORDS_END := 3.0
## Subtitles for it: [seconds into the line, text]; "" clears.
const FIRST_WORDS_CUES := [
	[0.2, "There is a whole world beyond these walls."],
	[3.6, ""],
]
## Her reaction the first time she comes within sight of a guarded guano pile.
const SWARM_SIGHTED := preload("res://audio/voice/of_course_something_is_already_living_in_it.mp3")
## Only "Of course…" is used: playback stops in the pause before the rest
## of the recording ("something is already living in it").
const SWARM_SIGHTED_END := 1.85
const SWARM_SIGHTED_CUES := [
	[0.15, "Of course…"],
	[2.6, ""],
]
## Flat distance to a swarm's pile at which she notices it (about where the
## fog lets you see the swarm).
const SWARM_SIGHT_DISTANCE := 8.0
## On sighting it she stops short and faces the swarm; the line comes after a
## beat, and she can move again partway into it.
const SWARM_SIGHTED_BEAT := 0.7
const SWARM_SIGHTED_HALT := 1.7
## The recording is ~6 dB quieter than her first words; this levels them.
const SWARM_SIGHTED_GAIN_DB := 5.0
## Her screams while a swarm stings her. One recording holds four takes;
## each is [start, end] seconds. A take plays as contact begins, then another
## every few seconds while she stays engulfed, never the same one twice.
const SCREAMS := preload("res://audio/voice/attacked_by_swarm_scream.mp3")
const SCREAM_TAKES := [[0.08, 0.52], [0.66, 1.16], [1.38, 2.06], [2.38, 3.26]]
const SCREAM_GAP_MIN := 2.6
const SCREAM_GAP_MAX := 4.2
## The recording peaks hot; this sits it level with her spoken lines.
const SCREAM_GAIN_DB := -6.0
static var _swarm_line_played := false
## Flat distance from the hearth where the dwelling platform ends. The shelf
## is level out to ~9-10 m, then a low lip and a drop to the basin floor.
const PLATFORM_RADIUS := 10.5
## How far the cave drone and music dip while she speaks.
const VOICE_DUCK_DB := -7.0
## Only once per launch: reloading the level doesn't repeat her first words.
static var _first_words_played := false

@export var walker_path: NodePath
@export var spawn_path: NodePath
## Where the walker wakes after a collapse. Falls back to spawn_path.
@export var respawn_path: NodePath
@export_group("Guano deposits")
@export var deposits: Array[NodePath] = []
## One per deposit: depleted, common, rich or pristine.
@export var deposit_quality: PackedStringArray = ["rich", "rich", "common"]
## Kilograms each deposit holds when full.
@export var deposit_kg: PackedFloat32Array = [4.0, 6.0, 3.0]
## Seconds for a deposit to regrow one kilogram (provisional).
@export var regrow_seconds_per_kg := 120.0
@export_group("Cultivation")
@export var beds: Array[NodePath] = []
## Index of a bed that starts ready to harvest, so day one opens with food.
@export var starter_bed := 0
@export var cremini_seconds := 60.0
@export var fibre_seconds := 90.0
@export var violet_seconds := 120.0
## Seconds a thrown Violet Cap holds a swarm.
@export var lure_seconds := 15.0
## How long a picked wild Cremini patch takes to push up each new cap.
@export var wild_cap_seconds := 60.0
## Planters (nodes in group "planter", such as the interactive beds) are beds
## too, and show the crop growing in them. Each crop's models run from first
## growth to ready: all but the last share the growing time equally, the last
## stands in the bed when it is ready to pick.
@export var cremini_stage_scenes: Array[PackedScene] = [
	preload("res://terrain/mushrooms/cremini_stage_1.glb"),
	preload("res://terrain/mushrooms/cremini_stage_2.glb"),
	preload("res://terrain/mushrooms/cremini_stage_3.glb"),
	preload("res://terrain/mushrooms/cremini_stage_4.glb"),
]
## Threadcaps, the fibrous fungi a bed grows for fibre.
@export var threadcap_stage_scenes: Array[PackedScene] = [
	preload("res://terrain/mushrooms/mushroom_threadcap_stage_01.glb"),
	preload("res://terrain/mushrooms/mushroom_threadcap_stage_02.glb"),
	preload("res://terrain/mushrooms/mushroom_threadcap_stage_03.glb"),
]
## Threadcaps keep their mycelium when cut: after a harvest the cluster drops to
## this size and grows back to full over the regrow time, ready to cut again.
@export var threadcap_regrow_seconds := 300.0
@export var threadcap_cut_scale := 0.45
## How much of a planter's soil (measured inside its rim) the crop covers.
@export var planter_crop_fill := 0.7
@export_group("Dwelling")
@export var hearth: NodePath
## Distance from the hearth that still counts as being at the dwelling.
@export var dwelling_radius := 9.0
@export_group("Creatures")
@export var chitin_source: NodePath
@export var chitin_per_harvest := 2
@export var chitin_regrow_seconds := 240.0
## Deposits (by index in the list above) that a guano swarm guards.
## Abandoned roosts (depleted guano) usually have none.
@export var swarm_deposits: PackedInt32Array = [0, 1, 2]

const STAGES := 4
const CROP_NAME := {"cremini": "Cremini", "fungal_thread": "fibre fungi", "violet_cap": "Violet Caps"}

var survival: Node
var walker: Node3D
var hud: CanvasLayer
var _stations: Array[Dictionary] = []
var _focus: Dictionary = {}
var _gather_progress := 0.0
var _gather_block := 0.0
var _hearth_reserve_ml := 0.0
## Set by the first wild Cremini picked: a living culture the beds can grow from.
var cremini_cultured := false
var swarms: Array[VaelmoraGuanoSwarm] = []
## Saving and loading (F5 / F9); see save_game.gd.
var save_game: Node
## True while a voice line plays, so lines never talk over each other.
var _speaking := false
var _was_stung := false
var _scream_wait := 0.0
var _last_take := -1


func _ready() -> void:
	survival = get_node("/root/Survival")
	walker = get_node_or_null(walker_path) as Node3D
	if walker == null:
		push_warning("Survival loop: no walker at %s" % walker_path)
		return
	survival.active = true
	survival.died.connect(_on_died)
	_build_stations()
	hud = HUD.new()
	hud.walker = walker
	add_child(hud)
	_spawn_swarm.call_deferred()
	save_game = SaveGame.new()
	save_game.name = "Save Game"
	save_game.loop = self
	add_child(save_game)
	if save_game.load_on_start():
		await get_tree().create_timer(1.2).timeout
		survival.say("Welcome back.  F5 saves, F9 loads the last save, Shift+F9 starts over.", P.MYCELIUM_WHITE)
		return
	await get_tree().create_timer(1.2).timeout
	survival.say("Light keeps you alive today.  Cultivation keeps you alive tomorrow.  Guano makes both possible.", P.MYCELIUM_WHITE)
	await get_tree().create_timer(5.5).timeout
	survival.say("A bed by the dwelling is ready to harvest.", P.BIO_TEAL)


func _exit_tree() -> void:
	if survival != null:
		survival.active = false
	var voice_bus := AudioServer.get_bus_index(VOICE_BUS)
	if voice_bus > 0:
		AudioServer.remove_bus(voice_bus)


# ------------------------------------------------------------------ voice

const VOICE_BUS := &"Voice"


## Plays a line in the walker's voice through the cave voice bus, ducking the
## ambience under it and showing `cues` as subtitles. Returns when the line ends.
## `end_at` (seconds, 0 = whole recording) stops the line early with a short
## fade, for recordings where only the opening is wanted.
func _speak(line: AudioStream, cues: Array = [], gain_db := 0.0, end_at := 0.0) -> void:
	_speaking = true
	var player := AudioStreamPlayer.new()
	player.stream = line
	player.volume_db = gain_db
	player.bus = _voice_bus()
	# Finishes even if the inventory pauses the game mid-line.
	player.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(player)
	var ambience := _ambience_players()
	_duck(ambience, VOICE_DUCK_DB, 0.6)
	player.play()
	_run_subtitles(cues)
	if end_at > 0.0 and end_at < line.get_length():
		await get_tree().create_timer(end_at).timeout
		var fade := create_tween()
		fade.tween_property(player, "volume_db", gain_db - 40.0, 0.08)
		await fade.finished
		player.stop()
	else:
		await player.finished
	_speaking = false
	_duck(ambience, -VOICE_DUCK_DB, 2.5)
	# Let the reverb tail ring out before freeing the player.
	await get_tree().create_timer(2.0).timeout
	player.queue_free()


## Combines every swarm's stinging into the walker's flag and screams for her.
func _check_stung(delta: float) -> void:
	var stung := false
	for s in swarms:
		if is_instance_valid(s) and s.stinging:
			stung = true
			break
	walker.set("swarm_contact", stung)
	_scream_wait -= delta
	if stung and (not _was_stung or _scream_wait <= 0.0):
		_scream()
		_scream_wait = randf_range(SCREAM_GAP_MIN, SCREAM_GAP_MAX)
	_was_stung = stung


func _scream() -> void:
	var take := randi() % SCREAM_TAKES.size()
	if take == _last_take:
		take = (take + 1) % SCREAM_TAKES.size()
	_last_take = take
	var span: Array = SCREAM_TAKES[take]
	var player := AudioStreamPlayer.new()
	player.stream = SCREAMS
	player.volume_db = SCREAM_GAIN_DB + randf_range(-1.5, 0.5)
	player.pitch_scale = randf_range(0.97, 1.04)
	player.bus = _voice_bus()
	add_child(player)
	player.play(span[0])
	await get_tree().create_timer((span[1] - span[0]) / player.pitch_scale).timeout
	var fade := create_tween()
	fade.tween_property(player, "volume_db", player.volume_db - 40.0, 0.06)
	await fade.finished
	player.stop()
	await get_tree().create_timer(2.0).timeout
	player.queue_free()


## The first time she steps off the dwelling platform, she says her first words.
func _check_first_words() -> void:
	if _first_words_played or _speaking:
		return
	var h: Variant = _first("hearth")
	if h == null or _flat_distance(h.node) < PLATFORM_RADIUS:
		return
	_first_words_played = true
	_speak(FIRST_WORDS, FIRST_WORDS_CUES, FIRST_WORDS_GAIN_DB, FIRST_WORDS_END)


## The first time she comes within sight of a guarded pile, she remarks on it.
func _check_swarm_sighted() -> void:
	if _swarm_line_played or _speaking:
		return
	for swarm in swarms:
		var home := swarm.global_position + swarm._home
		if Vector2(walker.global_position.x - home.x, walker.global_position.z - home.z).length() < SWARM_SIGHT_DISTANCE:
			_swarm_line_played = true
			# Hold other lines off through the pause before she speaks.
			_speaking = true
			if walker.has_method("halt"):
				walker.halt(SWARM_SIGHTED_HALT, home)
			await get_tree().create_timer(SWARM_SIGHTED_BEAT).timeout
			_speak(SWARM_SIGHTED, SWARM_SIGHTED_CUES, SWARM_SIGHTED_GAIN_DB, SWARM_SIGHTED_END)
			return


func _run_subtitles(cues: Array) -> void:
	var at := 0.0
	for cue in cues:
		await get_tree().create_timer(float(cue[0]) - at).timeout
		at = float(cue[0])
		if hud != null:
			hud.set_subtitle(str(cue[1]))


## The voice's own bus: a tighter, clearer cave than the Cave bus, whose long
## wet reverb and echo would smear the words. Dry recording in, cavern out.
func _voice_bus() -> StringName:
	if AudioServer.get_bus_index(VOICE_BUS) >= 0:
		return VOICE_BUS
	var index := AudioServer.bus_count
	AudioServer.add_bus(index)
	AudioServer.set_bus_name(index, VOICE_BUS)
	AudioServer.set_bus_send(index, &"Master")
	var highpass := AudioEffectHighPassFilter.new()
	highpass.cutoff_hz = 95.0
	AudioServer.add_bus_effect(index, highpass)
	# Rock swallows the air in a voice: soften the top end a little.
	var lowpass := AudioEffectLowPassFilter.new()
	lowpass.cutoff_hz = 8500.0
	lowpass.resonance = 0.5
	AudioServer.add_bus_effect(index, lowpass)
	var reverb := AudioEffectReverb.new()
	reverb.predelay_msec = 45.0
	reverb.predelay_feedback = 0.25
	reverb.room_size = 0.78
	reverb.damping = 0.55
	reverb.spread = 0.85
	reverb.hipass = 0.25
	reverb.dry = 0.92
	reverb.wet = 0.24
	AudioServer.add_bus_effect(index, reverb)
	# A faint slap off the far basin wall.
	var echo := AudioEffectDelay.new()
	echo.dry = 1.0
	echo.tap1_active = true
	echo.tap1_delay_ms = 190.0
	echo.tap1_level_db = -22.0
	echo.tap1_pan = -0.15
	echo.tap2_active = true
	echo.tap2_delay_ms = 410.0
	echo.tap2_level_db = -30.0
	echo.tap2_pan = 0.2
	echo.feedback_active = false
	AudioServer.add_bus_effect(index, echo)
	return VOICE_BUS


## The level's ambient beds (drone, music, hum) to duck under a voice line.
func _ambience_players() -> Array[AudioStreamPlayer]:
	var out: Array[AudioStreamPlayer] = []
	var atmosphere := get_parent().get_node_or_null(^"Atmosphere")
	if atmosphere != null:
		for node in atmosphere.find_children("*", "AudioStreamPlayer", true, false):
			out.append(node as AudioStreamPlayer)
	return out


func _duck(players: Array[AudioStreamPlayer], by_db: float, seconds: float) -> void:
	for p in players:
		if is_instance_valid(p):
			create_tween().tween_property(p, "volume_db", p.volume_db + by_db, seconds)


# --------------------------------------------------------------- stations

func _build_stations() -> void:
	for i in deposits.size():
		var node := get_node_or_null(deposits[i]) as Node3D
		if node == null:
			continue
		var kg: float = deposit_kg[i] if i < deposit_kg.size() else 4.0
		_stations.append({
			"kind": "deposit", "node": node, "radius": _reach_of(node),
			"quality": deposit_quality[i] if i < deposit_quality.size() else "common",
			"kg": kg, "max_kg": kg, "base_scale": node.scale,
		})
	for i in beds.size():
		var node := get_node_or_null(beds[i]) as Node3D
		if node == null:
			continue
		var bed := {"kind": "bed", "node": node, "radius": _reach_of(node),
			"crop": "", "elapsed": 0.0, "duration": 0.0, "yield": 0, "item": ""}
		bed["label"] = _bed_label(node)
		if i == starter_bed:
			bed.crop = "cremini"
			bed.duration = cremini_seconds
			bed.elapsed = cremini_seconds
			bed.yield = 5
			bed.item = "cremini"
		_stations.append(bed)
		_update_bed_visual(bed)
	for planter in get_tree().get_nodes_in_group(&"planter"):
		var node := planter as Node3D
		if node == null or _stations.any(func(st: Dictionary) -> bool: return st.node == node):
			continue
		var bed := {"kind": "bed", "node": node, "radius": _reach_of(node),
			"crop": "", "elapsed": 0.0, "duration": 0.0, "yield": 0, "item": "",
			"planter": true, "crop_stage": ""}
		_measure_planter(bed)
		bed["label"] = _bed_label(node)
		_stations.append(bed)
		_update_bed_visual(bed)
	var h := get_node_or_null(hearth) as Node3D
	if h != null:
		_stations.append({"kind": "hearth", "node": h, "radius": 2.6})
	var c := get_node_or_null(chitin_source) as Node3D
	if c != null:
		_stations.append({"kind": "carcass", "node": c, "radius": _reach_of(c), "ready": true, "regrow": 0.0})
	for patch in get_tree().get_nodes_in_group(&"wild_cremini"):
		var node := patch as Node3D
		if node == null:
			continue
		var caps: int = node.call("cap_count") if node.has_method("cap_count") else 3
		_stations.append({"kind": "wild", "node": node, "radius": _reach_of(node), "caps": caps, "max_caps": caps, "regrow": 0.0})


# Reach from the prop's footprint, since the props are scaled very differently.
func _reach_of(node: Node3D) -> float:
	var r := 0.0
	for child in node.find_children("*", "MeshInstance3D", true, false):
		var mesh := child as MeshInstance3D
		var box := mesh.global_transform * mesh.get_aabb()
		var o := node.global_position
		r = maxf(r, maxf(maxf(absf(box.position.x - o.x), absf(box.end.x - o.x)), maxf(absf(box.position.z - o.z), absf(box.end.z - o.z))))
	return clampf(r, 0.6, 4.0) + 1.1


func _bed_label(node: Node3D) -> Label3D:
	var l := Label3D.new()
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.fixed_size = true
	l.pixel_size = 0.0016
	l.font_size = 26
	l.outline_size = 6
	l.outline_modulate = Color(P.ABYSSAL_BLACK, 0.8)
	l.modulate = Color(P.BIO_TEAL, 0.85)
	add_child(l)
	l.global_position = node.global_position + Vector3.UP * 1.6
	return l


func _spawn_swarm() -> void:
	for index in swarm_deposits:
		if index < 0 or index >= deposits.size():
			continue
		var pile := get_node_or_null(deposits[index]) as Node3D
		if pile == null:
			continue
		var swarm := VaelmoraGuanoSwarm.new()
		swarm.name = "Guano Swarm %d" % index
		swarm.setup(pile, walker)
		# Smaller deposits feed smaller swarms; richer ones guard harder.
		var kg: float = deposit_kg[index] if index < deposit_kg.size() else 4.0
		var size := clampf(kg / 6.0, 0.4, 1.0)
		swarm.workers = roundi(swarm.workers * size)
		swarm.carriers = roundi(swarm.carriers * size)
		swarm.gorged = roundi(swarm.gorged * size)
		var quality: String = deposit_quality[index] if index < deposit_quality.size() else "common"
		swarm.aggression = survival.QUALITY_SENSITIVITY.get(quality, 1.0)
		swarm.damage_scale = lerpf(0.6, 1.0, size)
		swarm.pursuit_reach = lerpf(0.8, 1.2, inverse_lerp(0.7, 1.6, swarm.aggression))
		add_child(swarm)
		swarms.append(swarm)


# --------------------------------------------------------------- per frame

func _process(delta: float) -> void:
	if walker == null:
		return
	_grow(delta)
	_check_stung(delta)
	var h: Variant = _first("hearth")
	survival.at_dwelling = walker.call("in_dwelling") or (h != null and _flat_distance(h.node) < dwelling_radius)
	survival.breathe(walker.get("powder_depth"), walker.get("stirring"), delta)
	_focus = _nearest()
	_gather_block = maxf(0.0, _gather_block - delta)
	if not _focus.is_empty() and _focus.kind == "deposit" and Input.is_physical_key_pressed(KEY_E) and _gather_block <= 0.0:
		# Gathering is a commitment: progress builds while E is held and is lost
		# if you let go before a handful comes free.
		var seconds: float = survival.PACE_SECONDS_PER_KG[_pace()] * _unit()
		_gather_progress += delta / seconds
		if _gather_progress >= 1.0:
			_gather_progress = 0.0
			_gather(_focus)
	else:
		_gather_progress = 0.0
	_update_prompt()
	_update_swarm_meter()
	_check_first_words()
	_check_swarm_sighted()


func _grow(delta: float) -> void:
	for s in _stations:
		match s.kind:
			"deposit":
				if s.kg < s.max_kg:
					s.kg = minf(s.max_kg, s.kg + delta / regrow_seconds_per_kg)
					_update_deposit_visual(s)
			"bed":
				if s.crop != "" and s.elapsed < s.duration:
					var before := _stage(s)
					s.elapsed = minf(s.duration, s.elapsed + delta)
					if s.get("planter", false):
						_show_crop_model(s)
					if s.elapsed >= s.duration:
						_update_bed_visual(s)
						if _flat_distance(s.node) > 6.0:
							survival.say("%s ready in the dwelling beds." % _crop_name(s.item), P.BIO_TEAL)
					elif _stage(s) != before:
						_update_bed_visual(s)
			"carcass":
				if not s.ready:
					s.regrow -= delta
					if s.regrow <= 0.0:
						s.ready = true
			"wild":
				if s.caps < s.max_caps:
					s.regrow += delta
					if s.regrow >= wild_cap_seconds:
						s.regrow = 0.0
						s.caps += 1
						s.node.set("caps_left", s.caps)


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.physical_keycode == KEY_G:
		drop_guano()
		get_viewport().set_input_as_handled()
		return
	if key.physical_keycode == KEY_B:
		throw_bait()
		get_viewport().set_input_as_handled()
		return
	if _focus.is_empty():
		return
	if key.physical_keycode == KEY_E:
		if _focus.kind != "deposit":
			_primary(_focus)
		get_viewport().set_input_as_handled()
	elif key.physical_keycode == KEY_F and _focus.kind == "bed":
		if _focus.crop == "":
			_plant(_focus, "fungal_thread")
		get_viewport().set_input_as_handled()
	elif key.physical_keycode == KEY_V and _focus.kind == "bed":
		if _focus.crop == "":
			_plant(_focus, "violet_cap")
		get_viewport().set_input_as_handled()


func _nearest() -> Dictionary:
	var best := {}
	var best_d := INF
	for s in _stations:
		var d := _flat_distance(s.node)
		if d < s.radius and d < best_d:
			best = s
			best_d = d
	return best


func _flat_distance(node: Node3D) -> float:
	var a := walker.global_position
	var b := node.global_position
	return Vector2(a.x - b.x, a.z - b.z).length()


func _first(kind: String) -> Variant:
	for s in _stations:
		if s.kind == kind:
			return s
	return null


# ---------------------------------------------------------------- actions

func _primary(s: Dictionary) -> void:
	match s.kind:
		"bed":
			if s.crop == "":
				if cremini_cultured:
					_plant(s, "cremini")
				else:
					survival.say("No Cremini culture to plant from.  Wild Cremini grow on the Mycelial Shelf:  follow the violet Bio-Lume west along the north wall.", P.AMBER)
			elif s.elapsed >= s.duration:
				_harvest(s)
		"hearth":
			_render_fuel()
		"carcass":
			_pry_chitin(s)
		"cache":
			_recover(s)
		"wild":
			_pick_wild(s)


func _gather(s: Dictionary) -> void:
	if s.kg < _unit():
		survival.say("The deposit is scraped bare. It will build up again.", P.TEXT_MUTED)
		_gather_block = 2.0
		return
	if survival.guano_room_units() <= 0:
		var cap: float = survival.guano_capacity()
		survival.say("You can't carry more than %.0f kg of guano%s." % [cap, " by hand" if cap <= 2.0 else ""], P.AMBER)
		_gather_block = 2.0
		return
	var left: int = survival.inventory().add("guano_" + s.quality, 1)
	if left > 0:
		survival.say("No room in the pack.", P.AMBER)
		_gather_block = 2.0
		return
	s.kg -= _unit()
	_update_deposit_visual(s)
	var pace := _pace()
	survival.guano_taken.emit(s.node, survival.PACE_AGITATION_PER_KG[pace] * _unit())
	# Scraping is loud, rushing louder: it carries through the spore field.
	var field := walker.get("field") as Node
	if field != null and field.has_signal("airborne_disturbance") and pace != survival.Pace.CAREFUL:
		field.emit_signal("airborne_disturbance", s.node.global_position, (3.0 if pace == survival.Pace.NORMAL else 6.0) + survival.noise() * 6.0)


func _pace() -> int:
	if Input.is_physical_key_pressed(KEY_CTRL):
		return survival.Pace.CAREFUL
	if Input.is_physical_key_pressed(KEY_SHIFT):
		return survival.Pace.RUSHED
	return survival.Pace.NORMAL


## What a kg gathered at this pace adds to the pile's swarm, as the swarm sees it.
func _agitation_per_kg(s: Dictionary, pace: int) -> float:
	var per_kg: float = survival.PACE_AGITATION_PER_KG[pace]
	for w in swarms:
		if is_instance_valid(w) and w.deposit == s.node:
			return per_kg * w.aggression * w.AGITATION_RATE
	return per_kg


func _unit() -> float:
	return survival.GUANO_UNIT_KG


func _plant(s: Dictionary, item: String) -> void:
	var taken: Dictionary = survival.take_guano(2, true)
	if taken.is_empty():
		survival.say("Planting needs 1 kg of guano.", P.AMBER)
		return
	var per_kg: int = survival.yield_for(taken)
	s.crop = item
	s.item = item
	s.elapsed = 0.0
	s.regrow = false
	match item:
		"cremini":
			s.duration = cremini_seconds
			s.yield = per_kg
		"fungal_thread":
			# Fibrous fungi give two strands of fibre per mushroom-equivalent.
			s.duration = fibre_seconds
			s.yield = per_kg * 2
		"violet_cap":
			# Violet Caps are slow and sparse: bait costs real cultivation.
			s.duration = violet_seconds
			s.yield = maxi(1, int(per_kg / 3.0))
	s.base_yield = s.yield
	_update_bed_visual(s)
	survival.say("Planted %s on %s.  Ready in %d s." % [_crop_name(item), _describe_taken(taken), roundi(s.duration)], P.BIO_TEAL)


func _harvest(s: Dictionary) -> void:
	var left: int = survival.inventory().add(s.item, s.yield)
	var got: int = s.yield - left
	if got <= 0:
		survival.say("No room in the pack.", P.AMBER)
		return
	if left > 0:
		s.yield = left
		survival.say("Harvested %d %s.  %d left in the bed." % [got, _crop_name(s.item), left], P.AMBER)
		return
	if s.item == "fungal_thread" and s.get("planter", false):
		# The threadcaps regrow from the same mycelium: cut back, not cleared.
		s.regrow = true
		s.elapsed = 0.0
		s.duration = threadcap_regrow_seconds
		s.yield = int(s.get("base_yield", got))
		var cut := (s.node as Node3D).get_node_or_null(^"Crop") as Node3D
		if cut != null:
			# The cluster drops back rather than snapping to its cut size.
			s.crop_tween = create_tween()
			s.crop_tween.tween_property(cut, "scale", _crop_size(s), 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		survival.say("Harvested %d %s.  They will grow back in %d min." % [got, _crop_name(s.item), roundi(threadcap_regrow_seconds / 60.0)], P.BIO_TEAL)
		_update_bed_visual(s)
		return
	survival.say("Harvested %d %s." % [got, _crop_name(s.item)], P.BIO_TEAL)
	s.crop = ""
	s.item = ""
	s.regrow = false
	_update_bed_visual(s)


func _pick_wild(s: Dictionary) -> void:
	if s.caps <= 0:
		survival.say("Picked clean.  New caps are already pushing up through the mycelium.", P.TEXT_MUTED)
		return
	var left: int = survival.inventory().add("cremini", s.caps)
	var got: int = s.caps - left
	if got <= 0:
		survival.say("No room in the pack.", P.AMBER)
		return
	s.caps -= got
	s.regrow = 0.0
	s.node.set("caps_left", s.caps)
	if not cremini_cultured:
		cremini_cultured = true
		survival.say("Picked %d wild Cremini, living mycelium still on the stems.  The dwelling beds can grow Cremini now." % got, P.BIO_TEAL)
	else:
		survival.say("Picked %d wild Cremini." % got, P.BIO_TEAL)


func _render_fuel() -> void:
	# Worst guano first: quality only matters for growing, so keep the best for beds.
	var taken: Dictionary = survival.take_guano(2, false)
	if taken.is_empty():
		survival.say("Rendering fuel needs 1 kg of guano.", P.AMBER)
		return
	_hearth_reserve_ml += survival.FUEL_ML_PER_KG
	var flasks := int(_hearth_reserve_ml / survival.FLASK_ML)
	_hearth_reserve_ml -= flasks * survival.FLASK_ML
	survival.inventory().add("lumen_oil", flasks)
	survival.say("Rendered %s into %d ml of lantern fuel  (%d flasks)." % [_describe_taken(taken), roundi(flasks * survival.FLASK_ML), flasks], P.BIO_TEAL)


func _pry_chitin(s: Dictionary) -> void:
	if not s.ready:
		survival.say("Nothing left worth prying loose. Scavengers will strip more shell in time.", P.TEXT_MUTED)
		return
	survival.inventory().add("chitin_shard", chitin_per_harvest)
	s.ready = false
	s.regrow = chitin_regrow_seconds
	survival.say("Pried %d chitin shards from the carcass." % chitin_per_harvest, P.BIO_TEAL)


func _on_died(dropped: Dictionary) -> void:
	if not dropped.is_empty():
		_make_cache(walker.global_position, dropped, "Where you fell")
	for swarm in swarms:
		if swarm.state in [VaelmoraGuanoSwarm.State.ATTACK, VaelmoraGuanoSwarm.State.PURSUIT, VaelmoraGuanoSwarm.State.DISTRACTED]:
			swarm._enter(VaelmoraGuanoSwarm.State.RETURN)
		swarm.exposure = 0.0
	var spawn := get_node_or_null(respawn_path) as Node3D
	if spawn == null:
		spawn = get_node_or_null(spawn_path) as Node3D
	if spawn == null:
		return
	walker.global_position = spawn.global_position + Vector3.UP * 0.3
	(walker as CharacterBody3D).velocity = Vector3.ZERO
	walker.set("swarm_contact", false)


# ------------------------------------------------------- drops and bait

## Drops all carried guano at the walker's feet: full speed back, load left behind.
func drop_guano() -> void:
	var dropped := {}
	for q in survival.QUALITY_ORDER:
		var n: int = survival.guano_units(q)
		if n > 0:
			dropped["guano_" + q] = survival.inventory().remove("guano_" + q, n)
	if dropped.is_empty():
		survival.say("You aren't carrying any guano.", P.TEXT_MUTED)
		return
	var kg := 0.0
	for id in dropped:
		kg += dropped[id] * _unit()
	_make_cache(walker.global_position, dropped, "Dropped load")
	survival.say("You let %.1f kg of guano fall and run light." % kg, P.AMBER)


## Throws a Violet Cap a few metres ahead. Stirred swarms in reach chase it.
func throw_bait() -> void:
	if survival.inventory().total_of("violet_cap") <= 0:
		survival.say("No Violet Caps to throw. Grow them in the dwelling beds (V).", P.TEXT_MUTED)
		return
	survival.inventory().remove("violet_cap", 1)
	var figure := walker.get_node_or_null(^"Figure") as Node3D
	var ahead := (figure.global_basis.z if figure != null else Vector3.FORWARD)
	ahead.y = 0.0
	var at := walker.global_position + ahead.normalized() * 3.0
	var bait := _bait_visual()
	add_child(bait)
	bait.global_position = at + Vector3.UP * 0.15
	var lured := 0
	for swarm in swarms:
		if swarm.lure(bait.global_position, lure_seconds):
			lured += 1
	if lured == 0:
		survival.say("The Violet Cap lands. Nothing stirred is near enough to care.", P.TEXT_MUTED)
	var t := create_tween()
	t.tween_interval(lure_seconds)
	t.tween_property(bait, "scale", Vector3.ONE * 0.01, 1.0)
	t.tween_callback(bait.queue_free)


func _bait_visual() -> Node3D:
	var root := Node3D.new()
	var cap := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = 0.14
	mesh.height = 0.16
	cap.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.36, 0.22, 0.42)
	mat.emission_enabled = true
	mat.emission = Color(0.62, 0.38, 0.86)
	mat.emission_energy_multiplier = 1.4
	cap.material_override = mat
	root.add_child(cap)
	var light := OmniLight3D.new()
	light.light_color = Color(0.62, 0.4, 0.9)
	light.light_energy = 0.8
	light.omni_range = 2.2
	root.add_child(light)
	return root


func _make_cache(at: Vector3, items: Dictionary, label_text: String) -> void:
	var node := Node3D.new()
	node.name = "Cache"
	add_child(node)
	node.global_position = at
	var bundle := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = 0.28
	mesh.height = 0.3
	bundle.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.32, 0.26, 0.2)
	mat.emission_enabled = true
	mat.emission = Color(P.AMBER)
	mat.emission_energy_multiplier = 0.25
	bundle.material_override = mat
	bundle.position.y = 0.12
	node.add_child(bundle)
	var label := _bed_label(node)
	label.modulate = Color(P.AMBER, 0.9)
	label.global_position = at + Vector3.UP * 1.0
	var s := {"kind": "cache", "node": node, "radius": 1.6, "items": items, "label": label, "title": label_text}
	_stations.append(s)
	_update_cache_label(s)


func _recover(s: Dictionary) -> void:
	var items: Dictionary = s.items
	var got := 0
	for id in items.keys():
		var want: int = items[id]
		if VaelmoraItems.def(id).get("category", "") == "guano":
			want = mini(want, survival.guano_room_units())
		if want <= 0:
			continue
		var left: int = survival.inventory().add(id, want)
		got += want - left
		items[id] -= want - left
		if items[id] <= 0:
			items.erase(id)
	if items.is_empty():
		survival.say("You recover everything you left.", P.BIO_TEAL)
		_stations.erase(s)
		s.label.queue_free()
		s.node.queue_free()
	elif got > 0:
		survival.say("You recover what you can carry. The rest stays.", P.AMBER)
		_update_cache_label(s)
	else:
		survival.say("No room to carry any of it.", P.AMBER)


func _cache_summary(items: Dictionary) -> String:
	var kg := 0.0
	var other := 0
	for id in items:
		if VaelmoraItems.def(id).get("category", "") == "guano":
			kg += items[id] * _unit()
		else:
			other += items[id]
	var parts := PackedStringArray()
	if kg > 0.0:
		parts.append("%.1f kg guano" % kg)
	if other > 0:
		parts.append("%d materials" % other)
	return "  ·  ".join(parts)


func _update_cache_label(s: Dictionary) -> void:
	(s.label as Label3D).text = "%s\n%s" % [s.title, _cache_summary(s.items)]


# ------------------------------------------------------------ swarm meter

func _update_swarm_meter() -> void:
	var best: VaelmoraGuanoSwarm = null
	var best_score := -1.0
	for swarm in swarms:
		var d := walker.global_position.distance_to(swarm.global_position + swarm._home)
		var score := swarm.agitation + (100.0 if swarm.state in [VaelmoraGuanoSwarm.State.ATTACK, VaelmoraGuanoSwarm.State.PURSUIT] else 0.0) - d
		if (d < 12.0 or swarm.agitation > 0.5 or swarm.state != VaelmoraGuanoSwarm.State.DORMANT) and score > best_score:
			best = swarm
			best_score = score
	if best == null:
		hud.set_swarm(0.0, "", false)
		return
	var text := "%d%%  ·  %s" % [roundi(best.agitation), best.STATE_NAME[best.state]]
	if best.exposure > 0.05:
		text += "  ·  stinging %d%%/s" % roundi(VaelmoraGuanoSwarm.exposure_rate(best.exposure) * best.damage_scale * (1.0 - survival.swarm_ward()))
	hud.set_swarm(best.agitation / 100.0, text, true)


# ----------------------------------------------------------------- visuals

func _update_deposit_visual(s: Dictionary) -> void:
	var full: float = s.kg / s.max_kg
	var base: Vector3 = s.base_scale
	s.node.scale = Vector3(base.x, base.y * lerpf(0.35, 1.0, full), base.z)


func _stage(s: Dictionary) -> int:
	if s.crop == "":
		return 0
	return mini(STAGES, int(s.elapsed / s.duration * STAGES) + 1)


func _update_bed_visual(s: Dictionary) -> void:
	var node: Node = s.node
	var label: Label3D = s.label
	if s.get("planter", false):
		_show_crop_model(s)
	if s.crop == "":
		node.set("growth_state", 0)
		label.text = ""
	elif s.elapsed >= s.duration:
		node.set("growth_state", 2)
		label.text = "%s  ·  ready" % _crop_name(s.item)
	else:
		node.set("growth_state", 1)
		var stage := _stage(s)
		label.text = "●".repeat(stage) + "○".repeat(STAGES - stage)


func _crop_stage_scenes(item: String) -> Array[PackedScene]:
	match item:
		"cremini":
			return cremini_stage_scenes
		"fungal_thread":
			return threadcap_stage_scenes
	return []


## Which crop model a planter shows: 0 none, then 1..n-1 through the growing
## time in equal parts, n when ready. Crops without models show the label alone.
func _crop_model_stage(s: Dictionary) -> int:
	var n := _crop_stage_scenes(s.crop).size()
	if s.crop == "" or n == 0:
		return 0
	if s.elapsed >= s.duration or n == 1 or s.get("regrow", false):
		return n
	return mini(n - 1, int(s.elapsed / s.duration * (n - 1)) + 1)


## The soil height and the width inside the rim, in the planter's own space,
## read from its mesh: the top of the ground near the middle, and the first
## ring out from it that rises clear of that ground.
func _measure_planter(s: Dictionary) -> void:
	var node: Node3D = s.node
	var to_local := node.global_transform.affine_inverse()
	var points := PackedVector3Array()
	for child in node.find_children("*", "MeshInstance3D", true, false):
		var mesh := (child as MeshInstance3D).mesh
		if mesh == null:
			continue
		var xf := to_local * (child as MeshInstance3D).global_transform
		for i in mesh.get_surface_count():
			for v: Vector3 in mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]:
				points.append(xf * v)
	var reach := 0.0
	for v in points:
		reach = maxf(reach, Vector2(v.x, v.z).length())
	var ring_top := func(r: float, band: float) -> float:
		var top := -INF
		for v in points:
			if absf(Vector2(v.x, v.z).length() - r) < band:
				top = maxf(top, v.y)
		return top
	var soil: float = ring_top.call(0.0, reach * 0.15)
	var inner := reach * 0.8
	var r := reach * 0.1
	while r < reach:
		if ring_top.call(r, reach * 0.03) > soil + reach * 0.05:
			inner = r
			break
		r += reach * 0.025
	s.soil = soil if is_finite(soil) else 0.0
	s.crop_width = inner * 2.0 * planter_crop_fill


func _show_crop_model(s: Dictionary) -> void:
	var stage := _crop_model_stage(s)
	var key := "%s:%d" % [s.crop, stage]
	var node: Node3D = s.node
	var size := _crop_size(s)
	if key == s.get("crop_stage", ""):
		var crop_now := node.get_node_or_null(^"Crop") as Node3D
		var settling: Tween = s.get("crop_tween")
		if crop_now != null and not (settling != null and settling.is_running()):
			crop_now.scale = size
		return
	s.crop_stage = key
	var old := node.get_node_or_null(^"Crop")
	if old != null:
		node.remove_child(old)
		old.queue_free()
	if stage == 0:
		return
	var crop := _crop_stage_scenes(s.crop)[stage - 1].instantiate() as Node3D
	crop.name = "Crop"
	node.add_child(crop)
	# Same turn for every stage in a bed, so the cluster grows in place.
	var turn := float(hash(str(node.get_path())) % 360)
	crop.position = Vector3(0.0, s.get("soil", 0.0), 0.0)
	crop.rotation_degrees.y = turn
	if is_inside_tree() and get_tree().get_frame() > 2:
		# A new stage pushes up out of the soil rather than popping in.
		crop.scale = size * Vector3(0.85, 0.6, 0.85)
		s.crop_tween = create_tween()
		s.crop_tween.tween_property(crop, "scale", size, 0.6).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	else:
		crop.scale = size


## The crop's scale in the planter. The stage models are 1 m across; undo any
## squash in the planter's own transform so the caps keep their shape, and
## shrink cut threadcaps back toward full size as they regrow.
func _crop_size(s: Dictionary) -> Vector3:
	var node: Node3D = s.node
	var squash := node.global_transform.basis.get_scale()
	var size := Vector3(1.0, squash.x / maxf(squash.y, 0.001), 1.0) * float(s.get("crop_width", 0.55))
	if s.get("regrow", false) and s.duration > 0.0:
		size *= lerpf(threadcap_cut_scale, 1.0, clampf(s.elapsed / s.duration, 0.0, 1.0))
	return size


func _crop_name(item: String) -> String:
	return CROP_NAME.get(item, item)


func _describe_taken(taken: Dictionary) -> String:
	var parts := PackedStringArray()
	for q in taken:
		parts.append("%.1f kg %s" % [taken[q] * survival.GUANO_UNIT_KG, q])
	return " + ".join(parts) + " guano"


# ------------------------------------------------------------------ prompt

func _update_prompt() -> void:
	if _focus.is_empty():
		hud.set_prompt("", "")
		return
	var s := _focus
	match s.kind:
		"deposit":
			var q: String = s.quality
			var info := "%s guano  ·  %d mushrooms/kg  ·  %.1f kg here" % [q.capitalize(), survival.QUALITY_YIELD[q], s.kg]
			var carry := "%.1f / %.0f kg carried" % [survival.guano_kg(), survival.guano_capacity()]
			if _gather_progress > 0.0:
				var pace := _pace()
				hud.set_prompt("%s gathering  %s" % [survival.PACE_NAME[pace], _progress_bar(_gather_progress)],
					"%.0f s per kg  ·  +%d%% agitation per kg     %s" % [survival.PACE_SECONDS_PER_KG[pace], roundi(_agitation_per_kg(s, pace)), carry])
			else:
				hud.set_prompt("Hold E  Gather      + Ctrl  careful      + Shift  rushed", info + "     " + carry)
		"bed":
			if s.crop == "":
				var have: float = survival.guano_kg()
				hud.set_prompt("E  Plant Cremini      F  Fibre fungi      V  Violet Caps" if cremini_cultured
					else "F  Fibre fungi      V  Violet Caps      Cremini:  find a wild culture",
					"Uses 1 kg guano, best first  ·  %.1f kg carried" % have if have >= 1.0 else "Needs 1 kg guano  ·  %.1f kg carried" % have)
			elif s.elapsed >= s.duration:
				hud.set_prompt("E  Harvest %d %s" % [s.yield, _crop_name(s.item)], "")
			elif s.get("regrow", false):
				var left := ceili(s.duration - s.elapsed)
				hud.set_prompt("%s regrowing" % _crop_name(s.item).capitalize(),
					"Ready to cut again in %d:%02d  ·  %d expected" % [left / 60, left % 60, s.yield])
			else:
				hud.set_prompt("%s growing" % _crop_name(s.item).capitalize(),
					"Stage %d / %d  ·  %d s left  ·  %d expected" % [_stage(s), STAGES, ceili(s.duration - s.elapsed), s.yield])
		"hearth":
			hud.set_prompt("E  Render 1 kg guano into fuel",
				"%d ml per kg, worst guano first  ·  %.1f kg carried" % [roundi(survival.FUEL_ML_PER_KG), survival.guano_kg()])
		"cache":
			hud.set_prompt("E  Recover your load", "%s  ·  %s" % [s.title, _cache_summary(s.items)])
		"wild":
			if s.caps > 0:
				hud.set_prompt("E  Pick %d wild Cremini" % s.caps,
					"A living culture for the beds" if not cremini_cultured else "One new cap every %d s" % roundi(wild_cap_seconds))
			else:
				hud.set_prompt("Picked clean", "Next cap in %d s" % ceili(wild_cap_seconds - s.regrow))
		"carcass":
			hud.set_prompt("E  Pry chitin" if s.ready else "Stripped carcass",
				"" if s.ready else "More in %d s" % ceili(s.regrow))


func _progress_bar(f: float) -> String:
	var n := clampi(int(f * 10.0), 0, 10)
	return "▰".repeat(n) + "▱".repeat(10 - n)
