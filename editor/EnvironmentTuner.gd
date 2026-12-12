extends RefCounted
class_name VaelmoraEnvironmentTuner

# Four independent knobs over the systems the level already owns: spore depth,
# ambient lighting, distance fog and bioluminescence. Nothing here edits an asset
# material on disk; glow tuning is a multiplier over the value each shared
# ShaderMaterial was authored with, and it is undone on exit.
const SPORE := &"spore"
const AMBIENT := &"ambient"
const FOG := &"fog"
const GLOW := &"glow"

const GLOW_PARAMS := ["glow_strength", "glow_energy", "cap_energy"]
const SURFACE_SUFFIX := "_surface.tres"

var level: Node
var field: Node
var atmosphere: Node
var fog_mesh: MeshInstance3D

# Authored values, captured once per session, so leave/restore is exact, and the
# numbers currently pushed into the level. Editing only ever touches live.
var home: Dictionary = {}
var live: Dictionary = {}
var glow_base: Dictionary = {}
var light_base: Dictionary = {}
var groups: Array[StringName] = [SPORE, AMBIENT, FOG, GLOW]
var names := {
	SPORE: "Spore Accumulation",
	AMBIENT: "Ambient Lighting",
	FOG: "Distance Fog",
	GLOW: "Bioluminescence",
}
var fields := {
	SPORE: {
		"maximum_depth": {"label": "Layer depth", "min": 0.05, "max": 1.2, "step": 0.01, "unit": " m"},
		"base_compaction": {"label": "Base compaction", "min": 0.0, "max": 1.0, "step": 0.01},
		"recovery_rate": {"label": "Recovery", "min": 0.001, "max": 0.1, "step": 0.001, "unit": " m/s"},
		"particle_intensity": {"label": "Disturbance", "min": 0.0, "max": 3.0, "step": 0.1},
		"detailed_radius": {"label": "Detail radius", "min": 2.0, "max": 30.0, "step": 0.5, "unit": " m"},
		"casts_shadows": {"label": "Powder shadows", "kind": "bool"},
	},
	AMBIENT: {
		"preset": {"label": "Preset", "kind": "enum", "options": ["Clear Cavern", "Standard Cavern", "Dense Spore Field", "Abyssal Darkness"]},
		"ambient_energy": {"label": "Ambient energy", "min": 0.0, "max": 3.0, "step": 0.01},
		"ambient_color": {"label": "Ambient tint", "kind": "color"},
		"directional_energy": {"label": "Cavern light", "min": 0.0, "max": 1.0, "step": 0.01},
		"bloom": {"label": "Bloom", "min": 0.0, "max": 1.0, "step": 0.01},
	},
	FOG: {
		"preview": {"label": "Fog preview", "kind": "bool"},
		"color": {"label": "Fog colour", "kind": "color"},
		"density": {"label": "Density", "min": 0.1, "max": 3.0, "step": 0.01},
		"clear_radius": {"label": "Clear radius", "min": 0.5, "max": 20.0, "step": 0.1, "unit": " m"},
		"transition": {"label": "Transition", "min": 1.0, "max": 40.0, "step": 0.1, "unit": " m"},
		"maximum": {"label": "Visibility cap", "min": 5.0, "max": 250.0, "step": 0.5, "unit": " m"},
		"falloff": {"label": "Darkness falloff", "min": 0.2, "max": 3.0, "step": 0.01},
		"height_fog": {"label": "Height fog", "min": 0.0, "max": 2.0, "step": 0.01},
	},
	GLOW: {
		"biolume_gain": {"label": "Glow gain", "min": 0.0, "max": 3.0, "step": 0.01},
		"light_gain": {"label": "Lantern gain", "min": 0.0, "max": 3.0, "step": 0.01},
	},
}


func bind(node: Node) -> void:
	level = node
	field = node.get_node_or_null("Spore Field")
	atmosphere = node.get_node_or_null("Atmosphere")
	if atmosphere:
		fog_mesh = atmosphere.get_node_or_null("Visibility") as MeshInstance3D
	capture_home()


func capture_home() -> void:
	glow_base.clear()
	light_base.clear()
	_gather_glow()
	home = {
		SPORE: {
			"maximum_depth": _read_prop(field, "maximum_depth", 0.6),
			"base_compaction": _read_prop(field, "base_compaction", 0.12),
			"recovery_rate": _read_prop(field, "recovery_m_per_second", 0.012),
			"particle_intensity": _read_prop(field, "particle_intensity", 1.0),
			"detailed_radius": _read_prop(field, "detailed_radius", 9.0),
			"casts_shadows": _read_prop(field, "powder_casts_shadows", false),
		},
		AMBIENT: {
			"preset": _read_prop(atmosphere, "preset", 1),
			"ambient_energy": _read_prop(atmosphere, "ambient_light_energy", 0.65),
			"ambient_color": _read_prop(atmosphere, "ambient_light_color", Color("#414C50")),
			"directional_energy": _read_prop(atmosphere, "directional_light_energy", 0.24),
			"bloom": _read_prop(atmosphere, "bloom_intensity", 0.0),
		},
		FOG: {
			"preview": _visible(fog_mesh),
			"color": _read_prop(atmosphere, "fog_color", Color("#202830")),
			"density": _read_prop(atmosphere, "fog_density", 1.0),
			"clear_radius": _read_prop(atmosphere, "clear_visibility_radius", 5.0),
			"transition": _read_prop(atmosphere, "fog_transition_distance", 15.0),
			"maximum": _read_prop(atmosphere, "maximum_visibility_distance", 40.0),
			"falloff": _read_prop(atmosphere, "darkness_falloff_strength", 1.0),
			"height_fog": _read_prop(atmosphere, "height_fog_intensity", 0.12),
			"stops": _read_prop(atmosphere, "visibility_stops", Vector4.ZERO),
		},
		GLOW: {"biolume_gain": 1.0, "light_gain": 1.0},
	}
	live = home.duplicate(true)


func snapshot() -> Dictionary:
	if live.is_empty():
		capture_home()
	return live.duplicate(true)


func apply(values: Dictionary) -> void:
	if values.is_empty():
		return
	if live.is_empty():
		capture_home()
	for group in values:
		var key := StringName(group)
		if not live.has(key) or not (values[group] is Dictionary):
			continue
		for field_name in values[group]:
			live[key][field_name] = values[group][field_name]
	write()


func restore() -> void:
	# A session of tuning cannot leak into gameplay: authored values go back into
	# the level, which also undoes every glow and lantern multiplier.
	if not home.is_empty():
		live = home.duplicate(true)
		write()


func set_value(group: StringName, key: String, value) -> void:
	if not live.has(group):
		live[group] = {}
	live[group][key] = value
	write_key(group, key, value)


func get_value(group: StringName, key: String):
	if live.has(group) and live[group].has(key):
		return live[group][key]
	return null


func label_for(group: StringName, key: String) -> String:
	if not fields.has(group):
		return key
	var spec: Dictionary = fields[group].get(key, {})
	return String(spec.get("label", key.capitalize()))


func spec_for(group: StringName, key: String) -> Dictionary:
	if not fields.has(group):
		return {}
	return fields[group].get(key, {})


func write() -> void:
	for group in live:
		for key in live[group]:
			write_key(group, key, live[group][key])


func write_key(group: StringName, key: String, value) -> void:
	match group:
		SPORE:
			_write_spore(key, value)
		AMBIENT:
			_write_ambient(key, value)
		FOG:
			_write_fog(key, value)
		GLOW:
			_write_glow(key, value)


func _write_spore(key: String, value) -> void:
	match key:
		"maximum_depth":
			_write_prop(field, "maximum_depth", value)
			_refresh_field()
		"base_compaction":
			_write_prop(field, "base_compaction", value)
			_refresh_field()
		"recovery_rate":
			_write_prop(field, "recovery_m_per_second", value)
		"particle_intensity":
			_write_prop(field, "particle_intensity", value)
		"detailed_radius":
			_write_prop(field, "detailed_radius", value)
		"casts_shadows":
			_write_prop(field, "powder_casts_shadows", value)
			_refresh_chunks(field)


func _write_ambient(key: String, value) -> void:
	match key:
		"preset":
			_write_prop(atmosphere, "preset", value)
		"ambient_energy":
			_write_prop(atmosphere, "ambient_light_energy", value)
		"ambient_color":
			_write_prop(atmosphere, "ambient_light_color", value)
		"directional_energy":
			_write_prop(atmosphere, "directional_light_energy", value)
		"bloom":
			_write_prop(atmosphere, "bloom_intensity", value)
	if atmosphere and atmosphere.has_method("apply_settings"):
		atmosphere.apply_settings()


func _write_fog(key: String, value) -> void:
	match key:
		"preview":
			if fog_mesh:
				fog_mesh.visible = bool(value)
			if atmosphere and atmosphere.has_method("apply_settings"):
				atmosphere.apply_settings()
		"color":
			_write_prop(atmosphere, "fog_color", value)
			if atmosphere and atmosphere.has_method("apply_settings"):
				atmosphere.apply_settings()
		"density":
			_write_prop(atmosphere, "fog_density", value)
		"clear_radius":
			_write_prop(atmosphere, "clear_visibility_radius", value)
		"transition":
			_write_prop(atmosphere, "fog_transition_distance", value)
		"maximum":
			_write_prop(atmosphere, "maximum_visibility_distance", value)
		"falloff":
			_write_prop(atmosphere, "darkness_falloff_strength", value)
		"height_fog":
			_write_prop(atmosphere, "height_fog_intensity", value)
		"stops":
			_write_prop(atmosphere, "visibility_stops", value)
	if atmosphere and atmosphere.has_method("apply_settings"):
		atmosphere.apply_settings()


func _write_glow(key: String, value) -> void:
	match key:
		"biolume_gain":
			for id in glow_base.keys():
				var material := instance_from_id(id) as ShaderMaterial
				if material == null:
					glow_base.erase(id)
					continue
				var entry: Dictionary = glow_base[id]
				material.set_shader_parameter(entry.param, float(entry.base) * float(value))
		"light_gain":
			var terrain = level.get_node_or_null("Terrain3D")
			if terrain and level.has_node("Cave Life"):
				terrain.material.set_shader_param("spill_gain", float(value))
				var powder = level.get_node("Spore Field")
				powder.clean_material.set_shader_parameter("spill_gain", float(value))
				for chunk in powder.chunks.values():
					chunk.material_override.set_shader_parameter("spill_gain", float(value))
			for id in light_base.keys():
				var light := instance_from_id(id) as OmniLight3D
				if light == null:
					light_base.erase(id)
					continue
				light.light_energy = float(light_base[id].base) * float(value)


# Shared ShaderMaterials are reached through the loaded assets rather than the
# scene tree, so a prop that is not instantiated yet is still tuned.
func _gather_glow() -> void:
	for node in _visual_nodes():
		for material in _materials_of(node):
			_remember(material)
	for path in _surface_paths():
		if ResourceLoader.exists(path):
			_remember(ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REUSE))


func _visual_nodes() -> Array:
	var found: Array = []
	if level:
		found.append_array(level.find_children("*", "MeshInstance3D", true, false))
		found.append_array(level.find_children("*", "OmniLight3D", true, false))
	return found


func _materials_of(node: Node) -> Array:
	var out: Array = []
	var instance := node as MeshInstance3D
	if instance:
		if instance.material_override:
			out.append(instance.material_override)
		if instance.mesh:
			for index in instance.mesh.get_surface_count():
				var surface := instance.get_active_material(index)
				if surface:
					out.append(surface)
		return out
	var light := node as OmniLight3D
	if light:
		out.append(light)
	return out


func _remember(resource) -> void:
	if resource == null or not is_instance_valid(resource):
		return
	var id: int = resource.get_instance_id()
	if glow_base.has(id) or light_base.has(id):
		return
	var light := resource as OmniLight3D
	if light:
		if light.get_parent() != null and light.name == &"Survey Lantern":
			return
		light_base[id] = {"base": light.light_energy}
		return
	var material := resource as ShaderMaterial
	if material == null or material.shader == null:
		return
	for param in GLOW_PARAMS:
		if not _shader_uses(material.shader, param):
			continue
		# An unset parameter resolves through the shader default, which is the
		# authored value; a null here would mean we cannot scale it safely.
		var stored = material.get_shader_parameter(param)
		if stored == null:
			continue
		glow_base[id] = {"param": param, "base": float(stored)}
		return


func _shader_uses(shader: Shader, param: String) -> bool:
	for candidate in shader.get_shader_uniform_list(true):
		if String(candidate.get("name", "")) == ("shader_parameter/" + param) or String(candidate.get("name", "")) == param:
			return true
	return false


func _surface_paths() -> Array[String]:
	var out: Array[String] = []
	for folder in ["res://terrain", "res://terrain/mushrooms", "res://terrain/atmosphere"]:
		for name in ResourceLoader.list_directory(folder):
			if name.ends_with(SURFACE_SUFFIX):
				var path: String = folder.path_join(name)
				if not out.has(path):
					out.append(path)
	return out


# The powder field caches its height/depth image, and the cache key hashes the
# terrain region files, so a depth change only needs a rebuild, not a new key.
func _refresh_field() -> void:
	if field == null or not is_instance_valid(field):
		return
	if field.has_method("refresh"):
		# Rebuilding the powder mesh releases collision shapes, so it waits for a
		# quiet frame instead of running inside the control's callback.
		field.call_deferred("refresh")
	else:
		push_warning("Construction Mode: the spore field has no refresh() hook, so depth changes apply on the next load.")


func _refresh_chunks(layer) -> void:
	if layer == null:
		return
	for chunk in layer.get_children():
		if chunk is MeshInstance3D:
			chunk.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if bool(layer.powder_casts_shadows) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _write_prop(target: Node, property: String, value) -> void:
	if target and is_instance_valid(target):
		target.set(StringName(property), value)


func _read_prop(target: Node, property: String, fallback):
	if target == null or not is_instance_valid(target):
		return fallback
	var value = target.get(StringName(property))
	return fallback if value == null else value


func _visible(node: Node) -> bool:
	return node != null and is_instance_valid(node) and node.visible
