shader_type spatial;
render_mode cull_disabled;
uniform sampler2D pigment : source_color, filter_linear_mipmap;
uniform sampler2D caps : source_color, filter_linear_mipmap;
uniform sampler2D roughness_map : filter_linear_mipmap;
uniform float glow_strength = 0.8;
varying float pulse;

void vertex() {
	float phase = dot(MODEL_MATRIX[3].xz, vec2(1.31, 2.73));
	pulse = 0.94 + 0.06 * sin(TIME * (0.70 + 0.18 * sin(phase)) + phase);
}

void fragment() {
	ALBEDO = texture(pigment, UV).rgb * vec3(0.52, 0.83, 0.89);
	ROUGHNESS = texture(roughness_map, UV).r;
	EMISSION = texture(caps, UV).rgb * glow_strength * pulse;
}
