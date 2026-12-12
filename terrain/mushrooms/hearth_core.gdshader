shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never, blend_add, fog_disabled;

// The hearth is the strongest thing in the basin and it was the weakest part of
// it: one gaussian of near-white is a disc, not a flame. A fire has a filament
// no wider than a coal, and the colour runs outward through yellow, orange and
// the deep red that dies against the soot. The lantern halos keep the single
// hot colour in lamp_halo.gdshader because a lamp does have a bulb.
uniform vec4 filament : source_color = vec4(1.0, 0.98, 0.93, 1.0);
uniform vec4 yellow : source_color = vec4(1.0, 0.79, 0.34, 1.0);
uniform vec4 orange : source_color = vec4(1.0, 0.38, 0.06, 1.0);
uniform vec4 deep_red : source_color = vec4(0.4, 0.05, 0.02, 1.0);
uniform float energy = 1.0;
uniform float core_size = 0.022;
uniform float bloom_size = 0.3;
uniform float veil_size = 0.52;
// Scales the lick alone. Shrinking the quad instead takes the veil with it, and
// the veil is what warms the doorway, so the fire's size has to be separable
// from the wash around it.
uniform float flame_scale = 1.0;
// How far the lick reaches up before the field closes. The script drives this
// from noise, so the flame is never the same height twice.
uniform float flare = 1.0;
uniform float turbulence = 0.07;

float hash21(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x), f.y);
}

float fbm(vec2 p) {
	return 0.55 * vnoise(p) + 0.3 * vnoise(p * 2.17 + 5.3) + 0.15 * vnoise(p * 4.73 - 1.9);
}

void vertex() {
	// Camera-facing, so the halo keeps a round silhouette in the isometric view
	// instead of foreshortening with the quad's orientation.
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	VERTEX.xy *= length(MODEL_MATRIX[0].xyz);
}

void fragment() {
	vec2 o = UV - vec2(0.5, 0.46);
	o.y /= 1.18 * flare;
	// Two fields at different speeds: a slow lean for the body of the lick and a
	// fast gust that tears the edge. A radially symmetric falloff is what made
	// the core read as a painted disc no matter how the light breathed.
	float lean = fbm(vec2(UV.x * 4.0, UV.y * 4.0 - TIME * 0.5)) - 0.5;
	o.x += lean * 0.05;
	float d = length(o) * 2.0;
	float gust = fbm(vec2(UV.x * 6.0 + 3.0, UV.y * 6.0 - TIME * 1.6)) - 0.5;
	d += gust * turbulence * smoothstep(0.04, 0.5, d);
	float df = d * flame_scale;

	float hot = exp(-df * df / (2.0 * core_size * core_size));
	float bloom = exp(-df * df / (2.0 * bloom_size * bloom_size));
	// Shrinking the lick takes its bloom with it, and the bloom was reaching the
	// doorway wall, so the veil is driven harder to hold the amber in its place.
	float veil = exp(-d * d / (2.0 * veil_size * veil_size)) * 0.7;
	vec3 ramp = mix(filament.rgb, yellow.rgb, smoothstep(0.0, 0.075, df));
	ramp = mix(ramp, orange.rgb, smoothstep(0.06, 0.26, df));
	ramp = mix(ramp, deep_red.rgb, smoothstep(0.24, 0.66, df));
	// The air around the coal stays warm rather than red, or the doorway loses
	// the amber the fire is lit to throw on the floor. Held closer to orange
	// than the old flat disc ever was, because the disc's wide bloom used to do
	// that washing and a shaped lick does not.
	vec3 ember_air = mix(orange.rgb, deep_red.rgb, 0.42);
	// Overdriven on purpose: the breath dips the halo energy by a tenth, and a
	// filament that only just clips white turns amber on the trough, which is
	// the flat disc this shader was written to remove.
	ALBEDO = (ramp * (hot * 4.2 + bloom * 1.15) + ember_air * veil) * energy;
	ALPHA = clamp(hot + bloom + veil, 0.0, 1.0);
}
