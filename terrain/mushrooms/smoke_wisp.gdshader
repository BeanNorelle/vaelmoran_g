shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, blend_mix, depth_draw_never, fog_disabled;

uniform vec4 smoke_tint : source_color = vec4(0.1, 0.11, 0.14, 1.0);
// Same ceiling as the motes: past about 0.5 the gaussian is still alive at the
// quad border and the puff shows a square edge.
uniform float softness = 0.42;

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	VERTEX.xy *= length(MODEL_MATRIX[0].xyz);
}

void fragment() {
	float d = length(UV - 0.5) * 2.0;
	float puff = exp(-d * d / (2.0 * softness * softness));
	ALBEDO = smoke_tint.rgb;
	ALPHA = COLOR.a * puff;
}
