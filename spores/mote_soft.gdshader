shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, blend_add, depth_draw_never, fog_disabled;

uniform vec4 mote_tint : source_color = vec4(0.55, 0.82, 0.9, 1.0);
// Kept well under 0.5 so the falloff reaches the quad border before it stops:
// anything wider and the particle shows a square edge again.
uniform float softness = 0.42;

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	VERTEX.xy *= length(MODEL_MATRIX[0].xyz);
}

void fragment() {
	float d = length(UV - 0.5) * 2.0;
	// No hard core. A mote this close to the lens is out of focus, and the
	// absence of an edge is what separates it from the sharp arm's-length specks.
	float disc = exp(-d * d / (2.0 * softness * softness));
	ALPHA = COLOR.a * disc;
	ALBEDO = mote_tint.rgb * (0.35 + 0.65 * disc);
}
