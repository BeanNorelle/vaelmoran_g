shader_type spatial;

uniform sampler2D base_color : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap_anisotropic;
uniform sampler2D roughness_metallic : filter_linear_mipmap_anisotropic;
uniform vec4 glow_color : source_color = vec4(0.337255, 0.541176, 0.682353, 1.0);
uniform float glow_energy : hint_range(0.0, 4.0) = 1.6;
uniform vec4 mushroom_color : source_color = vec4(0.36, 0.92, 0.80, 1.0);
uniform float mushroom_energy : hint_range(0.0, 3.0) = 0.85;
varying vec3 model_position;
varying float cap_facing;

void vertex() {
	model_position = VERTEX;
	cap_facing = NORMAL.y;
}

float shelf_band(float height, float center, float half_width) {
	return 1.0 - smoothstep(half_width * 0.6, half_width, abs(height - center));
}

void fragment() {
	vec3 pigment = texture(base_color, UV).rgb;
	vec3 surface = texture(roughness_metallic, UV).rgb;
	ALBEDO = pigment;
	NORMAL_MAP = texture(normal_map, UV).rgb;
	ROUGHNESS = surface.g;
	METALLIC = surface.b;

	// The pendant hangs on the positive-X side of the single imported mesh.
	float pendant = smoothstep(0.065, 0.10, model_position.x)
		* smoothstep(0.61, 0.65, model_position.y)
		* (1.0 - smoothstep(0.77, 0.83, model_position.y));
	float grain = dot(pigment, vec3(0.2126, 0.7152, 0.0722));
	float flicker = 0.96 + 0.025 * sin(TIME * 2.7) + 0.015 * sin(TIME * 5.3);
	EMISSION = flicker * glow_color.rgb * glow_energy * pendant * (0.18 + 0.82 * sqrt(grain));
	// The shelves share the post mesh. Isolate their shallow caps and gills.
	float y = model_position.y;
	float shelves = max(shelf_band(y, 0.919, 0.018), shelf_band(y, 0.876, 0.024));
	shelves = max(shelves, shelf_band(y, 0.818, 0.023));
	shelves = max(shelves, max(shelf_band(y, 0.643, 0.023), shelf_band(y, 0.600, 0.023)));
	shelves = max(shelves, max(shelf_band(y, 0.466, 0.034), shelf_band(y, 0.403, 0.035)));
	shelves = max(shelves, shelf_band(y, 0.297, 0.017));
	float near_base = max(shelf_band(y, 0.19, 0.015), shelf_band(y, 0.135, 0.018));
	shelves = max(shelves, near_base);
	float cap = shelves * smoothstep(0.35, 0.78, abs(cap_facing))
		* (1.0 - smoothstep(0.00, 0.055, model_position.x));
	EMISSION += mushroom_color.rgb * mushroom_energy * cap * (0.26 + 0.74 * sqrt(grain));
}
