extends Node3D

# Positional ambience for the Ash Basin, so places sound different:
#   the hearth crackles at the dwelling (heard as you come home);
#   wind moves along the central depression, the long ravine that crosses the
#     basin, loudest at its edge and gone a little way back from it;
#   now and then bats stir somewhere overhead in the dark, at a distance.
# The cave ambience bed itself is the Atmosphere's "Cave Drone" player.
# Instanced in basin_sculpt.tscn as a child of the basin root.

const CRACKLE := preload("res://audio/sfx/hearth_crackle.mp3")
const WIND := preload("res://audio/ambience/ravine_wind.mp3")
const BATS := preload("res://audio/sfx/bats.mp3")
## The bat recording is fourteen separate flurries with silence between; each
## is [start, end] seconds, read off its loudness envelope.
const BAT_TAKES := [
	[0.75, 2.1], [3.45, 4.85], [6.2, 7.0], [7.8, 9.75], [10.8, 14.1],
	[15.15, 16.8], [17.9, 19.0], [20.6, 23.35], [23.9, 24.7], [25.8, 27.45],
	[27.95, 29.35], [29.85, 31.8], [32.85, 35.9], [38.3, 40.8],
]
## Points just over the ravine's low side, along its length from the
## Mycelial Shelf end (north-west) to the far end (south-east).
const WIND_SPOTS := [
	Vector2(-46.0, -41.2), Vector2(-37.3, -27.9), Vector2(-22.6, -12.8),
	Vector2(-5.8, 0.3), Vector2(12.2, 19.5), Vector2(32.6, 49.9),
]

@export var hearth_path: NodePath = ^"../carapace_dwelling_02/Hearth Coal"
@export var walker_path: NodePath = ^"../Spore Field/Walker"
@export var terrain_path: NodePath = ^"../Terrain3D"
@export_group("Hearth")
@export_range(-40.0, 12.0, 0.5) var crackle_db := -6.0
## Distance (m) at which the crackle plays at crackle_db; it halves (-6 dB)
## with each doubling beyond.
@export var crackle_reach := 3.0
@export_group("Ravine wind")
@export_range(-40.0, 12.0, 0.5) var wind_db := -8.0
@export var wind_reach := 6.0
@export var wind_max_distance := 26.0
@export_group("Bats")
@export_range(-40.0, 12.0, 0.5) var bats_db := -12.0
## Seconds between flurries, picked at random in this range.
@export var bats_gap := Vector2(35.0, 80.0)
## How far from her a flurry happens (m), and how high above.
@export var bats_distance := Vector2(14.0, 22.0)
@export var bats_height := Vector2(5.0, 9.0)

var _rng := RandomNumberGenerator.new()
var _bats := AudioStreamPlayer3D.new()
var _bats_left := 0.0
var _until_bats := 0.0
var _last_take := -1


func _ready() -> void:
	_rng.randomize()
	_until_bats = _rng.randf_range(12.0, 25.0)
	var hearth := get_node_or_null(hearth_path) as Node3D
	if hearth != null:
		var crackle := _player("Hearth Crackle", CRACKLE, crackle_db, crackle_reach, 24.0)
		crackle.global_position = hearth.global_position + Vector3.UP * 0.3
		# Rooms damp the top of a fire a little, even close by.
		crackle.attenuation_filter_cutoff_hz = 7000.0
		crackle.play(_rng.randf_range(0.0, CRACKLE.get_length()))
	var data: Terrain3DData = null
	var terrain := get_node_or_null(terrain_path)
	if terrain != null:
		data = terrain.get("data")
	for i in WIND_SPOTS.size():
		var spot: Vector2 = WIND_SPOTS[i]
		var y := 4.0
		if data != null:
			var h := data.get_height(Vector3(spot.x, 0.0, spot.y))
			if not is_nan(h):
				y = h + 2.0
		var wind := _player("Ravine Wind %d" % (i + 1), WIND, wind_db, wind_reach, wind_max_distance)
		wind.global_position = Vector3(spot.x, y, spot.y)
		# One recording at six points: offset and detune each so they don't phase.
		wind.pitch_scale = 0.9 + 0.04 * i
		wind.play(fmod(9.7 * i, WIND.get_length()))
	_bats.name = "Bats"
	_bats.stream = BATS
	_bats.volume_db = bats_db
	_bats.unit_size = 6.0
	_bats.max_distance = 45.0
	_bats.bus = &"Cave"
	add_child(_bats)


func _player(node_name: String, stream: AudioStream, db: float, reach: float, max_distance: float) -> AudioStreamPlayer3D:
	var player := AudioStreamPlayer3D.new()
	player.name = node_name
	player.stream = stream
	player.volume_db = db
	player.unit_size = reach
	player.max_distance = max_distance
	add_child(player)
	return player


func _process(delta: float) -> void:
	if _bats.playing:
		_bats_left -= delta
		if _bats_left <= 0.0:
			_bats.stop()
	_until_bats -= delta
	if _until_bats > 0.0:
		return
	_until_bats = _rng.randf_range(bats_gap.x, bats_gap.y)
	var walker := get_node_or_null(walker_path) as Node3D
	if walker == null:
		return
	var take := _rng.randi_range(0, BAT_TAKES.size() - 1)
	if take == _last_take:
		take = (take + 1) % BAT_TAKES.size()
	_last_take = take
	var span: Array = BAT_TAKES[take]
	var away := Vector2.from_angle(_rng.randf_range(-PI, PI)) * _rng.randf_range(bats_distance.x, bats_distance.y)
	_bats.global_position = walker.global_position + Vector3(away.x, _rng.randf_range(bats_height.x, bats_height.y), away.y)
	_bats.pitch_scale = _rng.randf_range(0.93, 1.07)
	_bats_left = (float(span[1]) - float(span[0])) / _bats.pitch_scale
	_bats.play(float(span[0]))
