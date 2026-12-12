shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never, blend_add, fog_disabled;

uniform vec4 halo_color : source_color = vec4(0.62, 0.9, 1.0, 1.0);
// Alpha blends the core toward this colour, so a flame can be white-hot in the
// middle and still fall off orange. One hue for both clipped the whole halo to
// yellow, because the core term is what the tonemapper's shoulder catches.
uniform vec4 core_color : source_color = vec4(0.0);
uniform float energy = 1.0;
uniform float core_size : hint_range(0.01, 0.4) = 0.07;
uniform float bloom_size : hint_range(0.05, 0.5) = 0.26;
uniform float veil_size : hint_range(0.1, 0.5) = 0.46;

void vertex() {
	// Camera-facing, so the halo keeps a round silhouette in the isometric view
	// instead of foreshortening with the quad's orientation.
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	VERTEX.xy *= length(MODEL_MATRIX[0].xyz);
}

void fragment() {
	float d = length(UV - 0.5) * 2.0;
	float core = exp(-d * d / (2.0 * core_size * core_size));
	float bloom = exp(-d * d / (2.0 * bloom_size * bloom_size));
	float veil = exp(-d * d / (2.0 * veil_size * veil_size)) * 0.3;
	// Three scales: a filament, the bulb, and the air around it. Only the widest
	// term makes the fixture read as the source of the pale pool on the floor.
	vec3 hot = mix(halo_color.rgb, core_color.rgb, core_color.a);
	ALBEDO = (hot * core * 2.2 + halo_color.rgb * (bloom * 1.05 + veil)) * energy;
	ALPHA = clamp(core + bloom + veil, 0.0, 1.0);
}
