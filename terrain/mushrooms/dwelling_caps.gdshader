shader_type spatial;
uniform sampler2D pigment : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap_anisotropic;
uniform sampler2D rough_metal : filter_linear_mipmap_anisotropic;
uniform vec4 cap_color : source_color = vec4(0.32, 0.90, 0.83, 1.0);
uniform float cap_energy : hint_range(0.0, 3.0) = 1.05;
varying vec3 local_position;
void vertex() {
	local_position = VERTEX;
}
// Positions are in the GLB's unscaled space. Flatten each mask to the shelf.
float cap(vec3 center, float radius) {
	vec3 delta = local_position - center;
	delta.y *= 2.8;
	return 1.0 - smoothstep(radius * 0.76, radius, length(delta));
}
void fragment() {
	vec3 base = texture(pigment, UV).rgb;
	vec3 rm = texture(rough_metal, UV).rgb;
	ALBEDO = base;
	NORMAL_MAP = texture(normal_map, UV).rgb;
	ROUGHNESS = rm.g;
	METALLIC = rm.b;
	float glow = max(cap(vec3(-0.221, 0.104, 0.114), 0.047), cap(vec3(-0.238, 0.100, 0.090), 0.031));
	glow = max(glow, cap(vec3(-0.263, 0.069, 0.041), 0.026));
	glow = max(glow, cap(vec3(-0.333, 0.091, -0.163), 0.039));
	glow = max(glow, cap(vec3(-0.336, 0.093, -0.196), 0.036));
	glow = max(glow, cap(vec3(-0.331, 0.101, -0.305), 0.043));
	glow = max(glow, cap(vec3(0.275, 0.076, 0.122), 0.030));
	glow = max(glow, cap(vec3(0.316, 0.073, 0.043), 0.034));
	EMISSION = cap_color.rgb * cap_energy * glow * (0.28 + sqrt(dot(base, vec3(0.213, 0.715, 0.072))));
}
