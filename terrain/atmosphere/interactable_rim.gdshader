shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled;
global uniform vec4 cave_walker;
varying float nearby;
varying float phase;

void vertex() {
	vec3 center = MODEL_MATRIX[3].xyz;
	nearby = (1.0 - smoothstep(2.0, 6.0, distance(center, cave_walker.xyz))) * step(0.0, cave_walker.w);
	phase = dot(center.xz, vec2(0.71, 0.43));
}

void fragment() {
	float rim = pow(1.0 - clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0), 2.6);
	ALBEDO = vec3(0.34, 0.54, 0.68);
	ALPHA = nearby * rim * (0.30 + 0.05 * sin(TIME * 0.85 + phase));
}
