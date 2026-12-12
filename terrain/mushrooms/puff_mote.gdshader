shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

uniform sampler2D disc : filter_linear;
void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	float phase = dot(origin, vec3(2.4, 1.8, 1.7));
	vec3 center = (VIEW_MATRIX * vec4(origin, 1.0)).xyz;
	center.xy += vec2(sin(TIME * 0.65 + phase), cos(TIME * 0.42 + phase)) * 0.022;
	// Preserve the imported cap and particle scale on the camera-facing quad.
	VERTEX = center + vec3(VERTEX.xy * vec2(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz)), 0.0);
	MODELVIEW_MATRIX = mat4(1.0);
}
void fragment() {
	ALBEDO = COLOR.rgb * vec3(0.78, 0.91, 1.08);
	ALPHA = min(1.0, COLOR.a * 1.4) * texture(disc, UV).a;
}
