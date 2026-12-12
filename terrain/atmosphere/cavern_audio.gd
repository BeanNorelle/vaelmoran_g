extends Node

# The basin already synthesizes its footsteps. Generate these short mono clips
# once as well, then let the audio mixer loop the hum and play occasional drips.
const RATE := 12000
var hum := AudioStreamPlayer.new()
var drip := AudioStreamPlayer3D.new()
var rng := RandomNumberGenerator.new()
var until_drip := 4.0
@onready var walker: Node3D = get_parent().get_parent().get_node("Spore Field/Walker")

func _ready() -> void:
	add_child(hum)
	add_child(drip)
	hum.stream = make_sound(true)
	hum.volume_db = -32.0
	hum.play()
	drip.stream = make_sound(false)
	drip.volume_db = -24.0
	drip.unit_size = 5.0
	drip.max_distance = 25.0
	drip.panning_strength = 1.3

func _process(delta: float) -> void:
	until_drip -= delta
	if until_drip > 0.0:
		return
	until_drip = rng.randf_range(5.0, 13.0)
	var offset := Vector2.from_angle(rng.randf_range(-PI, PI)) * rng.randf_range(4.0, 10.0)
	drip.global_position = walker.global_position + Vector3(offset.x, 2.0, offset.y)
	drip.pitch_scale = rng.randf_range(0.85, 1.12)
	drip.play()

func _exit_tree() -> void:
	hum.stop()
	drip.stop()
	hum.stream = null
	drip.stream = null

func _notification(what: int) -> void:
	if is_instance_valid(hum) and is_inside_tree() and (what == NOTIFICATION_DISABLED or what == NOTIFICATION_ENABLED):
		hum.stream_paused = what == NOTIFICATION_DISABLED
		drip.stream_paused = what == NOTIFICATION_DISABLED

func make_sound(is_hum: bool) -> AudioStreamWAV:
	var count := RATE * 4 if is_hum else RATE
	var pcm := PackedByteArray()
	pcm.resize(count * 2)
	for i in count:
		var t := float(i) / RATE
		var sample_value: float
		if is_hum:
			# Whole cycles across four seconds keep the loop seam quiet.
			sample_value = (0.42 * sin(TAU * 55.0 * t) + 0.18 * sin(TAU * 82.5 * t)) * (0.8 + 0.2 * cos(TAU * 0.25 * t))
		else:
			sample_value = drop(t) + 0.24 * drop(t - 0.17) + 0.09 * drop(t - 0.34)
		pcm.encode_s16(i * 2, roundi(sample_value * 30000.0))
	var stream := AudioStreamWAV.new()
	stream.mix_rate = RATE
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.data = pcm
	if is_hum:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_end = count
	return stream

func drop(t: float) -> float:
	if t < 0.0:
		return 0.0
	return sin(TAU * (830.0 * t + 80.0 * (1.0 - exp(-8.0 * t)))) * minf(1.0, t * 200.0) * exp(-t * 19.0) * 0.65
