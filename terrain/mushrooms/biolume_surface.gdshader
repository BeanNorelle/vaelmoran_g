shader_type spatial;
uniform sampler2D pigment : source_color, filter_linear_mipmap;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap;
uniform sampler2D rough_metal : filter_linear_mipmap;
uniform vec4 glow_color : source_color;
uniform float cap_height = 0.65;
uniform float glow_strength : hint_range(0.0, 3.0) = 0.85;
uniform bool luminous_gills = false;
uniform float crown_depth : hint_range(0.0, 1.0) = 0.0;
uniform float cap_tint : hint_range(0.0, 1.0) = 0.0;
uniform float edge_boost : hint_range(0.0, 2.0) = 0.0;
uniform float underside : hint_range(0.0, 2.0) = 0.0;
uniform float pulse_rate = 1.0;
uniform float pulse_phase = 0.0;
uniform float pulse_depth : hint_range(0.0, 0.5) = 0.085;
global uniform vec4 cave_walker;
global uniform vec4 cave_blue_lamp_a;
global uniform vec4 cave_blue_lamp_b;
uniform bool needs_blue_light = false;
varying float biolume;
varying float cap_normal_y;

float blue_exposure(vec3 center, vec4 lamp) {
	return step(0.01, lamp.w) * (1.0 - smoothstep(0.0, max(0.01, lamp.w), distance(center, lamp.xyz)));
}
varying float height_fraction;
void vertex() {
	vec3 center = MODEL_MATRIX[3].xyz;
	float seed = fract(sin(dot(center.xz, vec2(12.13, 4.31))) * 4137.1);
	biolume = mix(0.77, 1.02, seed) + pulse_depth * sin(TIME * mix(0.52, 0.92, seed) * pulse_rate + seed * 6.283 + pulse_phase);
	if (needs_blue_light) {
		float exposure = max(blue_exposure(center, cave_blue_lamp_a), blue_exposure(center, cave_blue_lamp_b));
		biolume *= max(exposure, blue_exposure(center, cave_walker));
	}
	// World-space up, so caps that are rotated or leaning in the level still
	// read their crown, shoulder and belly in the right places.
	cap_normal_y = normalize(mat3(MODEL_MATRIX) * NORMAL).y;
	height_fraction = VERTEX.y / cap_height;
}
void fragment() {
	vec3 color = texture(pigment, UV).rgb;
	vec3 rm = texture(rough_metal, UV).rgb;
	ALBEDO = color;
	ROUGHNESS = rm.g;
	METALLIC = rm.b;
	NORMAL_MAP = texture(normal_map, UV).rgb;
	float cap = smoothstep(0.12, 0.7, height_fraction);
	float markings = smoothstep(0.025, 0.68, max(color.r, max(color.g, color.b)));
	float top = smoothstep(-0.05, 0.85, cap_normal_y);
	float under = 1.0 - smoothstep(-0.55, 0.15, cap_normal_y);
	float shoulder = clamp(1.0 - top, 0.0, 1.0) * (1.0 - under) * cap;
	// A pale pigment lit evenly reads as chalk. Dropping the crown and pulling
	// the albedo toward the glow hue restores depth without touching the texel.
	ALBEDO *= mix(vec3(1.0), vec3(1.0 - crown_depth), top);
	ALBEDO = mix(ALBEDO, ALBEDO * (0.34 + glow_color.rgb) * 1.18, cap_tint * cap);
	float belly = underside;
	if (luminous_gills) {
		float gray = dot(color, vec3(0.213, 0.715, 0.072));
		ALBEDO = mix(ALBEDO, vec3(gray), 0.2 * top) * (1.0 - 0.16 * top);
		belly += 0.9;
	}
	float shape = cap * (0.14 + 0.86 * markings);
	// The belly lights the underside without dimming the crown: the camera looks
	// down, so a cap that only glows underneath reads as a black disc.
	EMISSION = biolume * glow_color.rgb * glow_strength * (shape + edge_boost * shoulder + belly * under);
}
