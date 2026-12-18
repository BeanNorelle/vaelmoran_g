shader_type spatial;
render_mode cull_disabled;

// Floor and backdrop of the animation sandbox: a flat colour with a world-space
// grid on the ground (0.5 m minor, 2 m major lines, red X and blue Z axes) that
// fades out up the backdrop curve and into the distance.

uniform vec3 base_color : source_color = vec3(0.42, 0.42, 0.44);
uniform vec3 line_color : source_color = vec3(0.30, 0.30, 0.32);
uniform float grid_strength : hint_range(0.0, 1.0) = 0.7;
uniform float fade_distance = 30.0;
uniform float roughness : hint_range(0.0, 1.0) = 0.92;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float lines(vec2 p, float spacing, float width) {
	vec2 q = p / spacing;
	vec2 g = abs(fract(q - 0.5) - 0.5) / max(fwidth(q), vec2(1e-5));
	return 1.0 - clamp(min(g.x, g.y) / width, 0.0, 1.0);
}

float axis(float coord, float width) {
	return 1.0 - clamp(abs(coord) / max(fwidth(coord), 1e-5) / width, 0.0, 1.0);
}

void fragment() {
	float on_floor = 1.0 - smoothstep(0.0, 0.03, world_pos.y);
	float fade = 1.0 - smoothstep(fade_distance * 0.4, fade_distance, length(world_pos.xz));
	float amount = grid_strength * on_floor * fade;
	float grid = max(lines(world_pos.xz, 0.5, 1.0) * 0.45, lines(world_pos.xz, 2.0, 1.4));
	vec3 color = mix(base_color, line_color, grid * amount);
	color = mix(color, vec3(0.75, 0.18, 0.16), axis(world_pos.z, 1.8) * amount);
	color = mix(color, vec3(0.16, 0.32, 0.78), axis(world_pos.x, 1.8) * amount);
	ALBEDO = color;
	ROUGHNESS = roughness;
	SPECULAR = 0.04;
}
