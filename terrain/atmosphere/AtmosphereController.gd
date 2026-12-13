extends Node3D

enum Preset { CLEAR_CAVERN, STANDARD_CAVERN, DENSE_SPORE_FIELD, ABYSSAL_DARKNESS }

@export var preset: Preset = Preset.STANDARD_CAVERN
@export var player: Node3D
@export var world_environment: WorldEnvironment
@export var cavern_light: DirectionalLight3D

@export_group("Lighting")
@export_range(0.0, 3.0, 0.01) var ambient_light_energy := 0.5
@export var ambient_light_color := Color("#414C50")
@export_range(0.0, 1.0, 0.01) var directional_light_energy := 0.12
@export_range(0.0, 0.5, 0.01) var bloom_intensity := 0.12
## Overall brightness, through a filmic curve: it lifts the ground and shadows
## while easing the glows, fire and lamps into their highlights instead of
## clipping them, so the cave gets lighter without going flat or pastel. Past
## ~1.6 the dwelling's colours start to wash out.
@export_range(0.5, 3.0, 0.01) var exposure := 1.45
@export_range(1.0, 16.0, 0.1) var white_point := 6.0

@export_group("Player visibility")
@export var fog_color := Color("#202830")
@export_range(0.1, 3.0, 0.01) var fog_density := 1.0
@export_range(0.0, 20.0, 0.1) var clear_visibility_radius := 5.0
## The distance for the 85%, 60%, 35%, and 10% visibility thresholds.
@export var visibility_distances := Vector4(10.0, 15.0, 20.0, 30.0)
@export var visibility_stops := Vector4(0.85, 0.60, 0.35, 0.10)
@export_range(5.0, 100.0, 0.1) var maximum_visibility_distance := 40.0
@export_range(0.2, 3.0, 0.01) var darkness_falloff_strength := 1.0
@export_range(0.0, 2.0, 0.01) var height_fog_intensity := 0.35

@onready var fog_mesh: MeshInstance3D = $Visibility
@onready var material: ShaderMaterial = fog_mesh.material_override

func _ready() -> void:
	apply_settings()
	_process(0.0)
	fog_mesh.show()

func apply_settings() -> void:
	var illumination: float = [1.12, 1.0, 0.9, 0.78][preset]
	var haze: float = [0.82, 1.0, 1.12, 1.3][preset]
	var environment := world_environment.environment
	environment.ambient_light_energy = ambient_light_energy * illumination
	environment.ambient_light_color = ambient_light_color
	environment.fog_light_color = fog_color
	environment.glow_enabled = bloom_intensity > 0.0
	environment.glow_intensity = bloom_intensity
	environment.glow_strength = bloom_intensity
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.tonemap_exposure = exposure
	environment.tonemap_white = white_point
	cavern_light.light_energy = directional_light_energy * illumination
	material.set_shader_parameter("basalt", fog_color)
	material.set_shader_parameter("abyss", environment.background_color)
	material.set_shader_parameter("density", fog_density * haze)
	material.set_shader_parameter("clear_radius", clear_visibility_radius)
	material.set_shader_parameter("visibility_distances", visibility_distances)
	material.set_shader_parameter("maximum_distance", maximum_visibility_distance)
	material.set_shader_parameter("falloff", darkness_falloff_strength)
	material.set_shader_parameter("height_fog", height_fog_intensity)
	var stops := visibility_stops.clamp(Vector4.ZERO, Vector4.ONE)
	stops.y = minf(stops.x, stops.y)
	stops.z = minf(stops.y, stops.z)
	stops.w = minf(stops.z, stops.w)
	material.set_shader_parameter("visibility_stops", stops)

var lantern_scale := 1.0

func _process(delta: float) -> void:
	var target_scale := 1.0
	if player.has_method("visibility_scale"):
		target_scale = float(player.call("visibility_scale"))
	lantern_scale = target_scale if delta == 0.0 else lerpf(lantern_scale, target_scale, 1.0 - exp(-2.0 * delta))
	material.set_shader_parameter("lantern_scale", lantern_scale)
	material.set_shader_parameter("player_position", player.global_position)
