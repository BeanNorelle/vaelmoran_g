shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_back, shadows_disabled;

// First pass of the overlay on every walker mesh: a thin pale rim so she
// separates from dark ground and the swarm. It keeps the depth test, so only
// the surface actually in front draws: her body under a close-fitting tunic
// stays under it instead of showing through as a ghost. Its next pass,
// walker_occluded.gdshader, draws her silhouette when a prop hides her.

uniform vec3 rim_color : source_color = vec3(0.82, 0.85, 0.81);
uniform float rim_strength = 0.55;
uniform float rim_power = 3.0;

varying float up;

void vertex() {
	up = clamp((MODEL_NORMAL_MATRIX * NORMAL).y * 0.5 + 0.6, 0.0, 1.0);
}

void fragment() {
	float facing = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	ALBEDO = rim_color;
	ALPHA = pow(1.0 - facing, rim_power) * rim_strength * mix(0.55, 1.0, up);
}
