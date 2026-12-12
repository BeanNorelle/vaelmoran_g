shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled, cull_back;

// A thin pale edge on the walker so she separates from dark ground and from
// the swarm at play zoom. Mycelium White, weighted toward her top edge.
uniform vec3 rim_color : source_color = vec3(0.82, 0.85, 0.81);
uniform float strength = 0.55;
uniform float power = 3.0;

varying float up;

void vertex() {
	up = clamp((MODEL_NORMAL_MATRIX * NORMAL).y * 0.5 + 0.6, 0.0, 1.0);
}

void fragment() {
	float rim = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), power);
	ALBEDO = rim_color * rim * strength * mix(0.55, 1.0, up);
}
