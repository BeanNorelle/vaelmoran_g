extends MeshInstance3D

# A coal that swells on one fixed period resolves into a switch. Two unrelated
# tempos plus a slow drift keep the threshold breathing, and driving the halo
# with the light makes the bloom flicker with the ember instead of next to it.
#
# Summed sines are periodic however many you stack, so the eye learns the cycle
# and the fire becomes a metronome behind a still disc. Simplex has no period to
# learn, and one field now drives the light and the height of the lick together,
# so a bright flare is also a tall one.

# The gain belongs to the silhouette alone. Simplex already spans about half its
# nominal range, which is a visible breath on the coal as it stands, and the
# same swing on the light relights the doorway twice a second. The lick can be
# loud because nothing else in the frame has to move with it.
const NOISE_GAIN := 2.2

@export_range(0.0, 1.0, 0.01) var flicker_depth := 0.3
@export_range(0.1, 4.0, 0.05) var tempo := 1.0
@export var light_path: NodePath = NodePath("Hearth Light")
@export var halo_path: NodePath = NodePath("Ember Halo")
@export_group("Fire")
@export var flame_color := Color(1, 0.4, 0.07)
@export var base_energy := 6.0
## Wide enough to reach the doorway walls and the basket, not just the pad of
## floor directly under the coal.
@export var reach := 6.8
## 2.0 is physically accurate; lower keeps a soft edge instead of a hard disc.
@export_range(0.5, 4.0, 0.05) var falloff := 1.7
## World-space offset from the coal. Low in the threshold: the fire sits inside
## the shell, so the carapace's exterior gets no direct light and only the arch
## and the forecourt are lit. Raising it put the light outside the shell's front
## shoulder and turned the whole dome into a paper lantern.
@export var light_offset := Vector3(-0.15, 0.4, 1.07)
@export var cast_shadows := true
@export_group("Halo")
## The ramp lives in the material: the core has to stay white-hot without
## dragging the falloff up with it, and a shader parameter is the only place
## that split can be held.
@export var halo_energy := 1.1

var _light: OmniLight3D
var _halo: ShaderMaterial
var _light_energy := 0.0
var _halo_energy := 0.0
var _time := 0.0
var _body := FastNoiseLite.new()
var _flare := FastNoiseLite.new()


func _ready() -> void:
	# Unrelated scales, so the two fields never align into a visible cycle.
	_body.frequency = 0.17
	_flare.frequency = 0.44
	_light = get_node_or_null(light_path) as OmniLight3D
	if _light != null:
		# Stated here instead of read back off the node: a lighting slider baked
		# into the scene quietly turns the fire back into a flat decal.
		_light.light_color = flame_color
		_light.omni_range = reach
		_light.omni_attenuation = falloff
		_light.global_position = global_position + light_offset
		_light.shadow_enabled = cast_shadows
		_light.light_size = 0.25
		_light.shadow_blur = 1.6
		_light.shadow_opacity = 0.92
		_light_energy = base_energy
	var halo := get_node_or_null(halo_path) as MeshInstance3D
	if halo != null:
		_halo = halo.material_override as ShaderMaterial
		if _halo != null:
			_halo_energy = halo_energy


func _process(delta: float) -> void:
	_time += delta
	var breath := _body.get_noise_1d(_time * 2.3 * tempo) * 0.62 \
		+ _flare.get_noise_1d(_time * 5.4 * tempo + 19.0) * 0.38
	var scale := 1.0 + flicker_depth * breath
	if _light != null:
		_light.light_energy = _light_energy * scale
	if _halo != null:
		_halo.set_shader_parameter("energy", _halo_energy * scale)
		# The lick rises on the swell instead of being scaled with it, or the
		# whole disc pulses and the flame still has no shape. Soft knee, not a
		# clamp: pinned at either stop the flame switches between two fixed
		# heights, which is the metronome this whole script exists to kill.
		# Based above one because the disc that used to be here washed the
		# doorway with a bloom no lick of this size reaches on its own.
		var lick := tanh(_flare.get_noise_1d(_time * 1.4 * tempo + 7.0) * NOISE_GAIN)
		_halo.set_shader_parameter("flare", 1.2 + 0.38 * lick)
