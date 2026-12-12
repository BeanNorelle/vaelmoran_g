shader_type canvas_item;

// Faint woven-mycelium texture laid over whatever the node draws (a flat
// colour or a StyleBoxFlat). Pinned to the screen, so neighbouring panels share
// one continuous weave instead of each restarting it.

uniform vec4 fibre_color : source_color = vec4(0.824, 0.847, 0.812, 1.0);
uniform float strength : hint_range(0.0, 0.3) = 0.05;
uniform float cell_px = 150.0;
uniform float vignette : hint_range(0.0, 1.0) = 0.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void fragment() {
	vec2 p = FRAGCOORD.xy / cell_px;
	float warp = noise(p * 1.3) * 5.0 + noise(p * 3.7) * 1.6;
	// Two crossing families of thin, wandering strands.
	float a = pow(abs(sin((p.x * 0.7 + p.y * 1.5 + warp) * 8.0)), 90.0);
	float b = pow(abs(sin((p.x * 1.6 - p.y * 0.4 + warp * 1.3) * 6.0)), 120.0);
	// Patchy, like mycelium that has only partly colonised the surface.
	float patch = smoothstep(0.3, 0.85, noise(p * 0.6 + 7.0));
	float f = (a * 0.8 + b * 0.6) * patch;
	vec3 rgb = mix(COLOR.rgb, fibre_color.rgb, clamp(f, 0.0, 1.0) * strength);
	float v = 1.0 - vignette * smoothstep(0.35, 0.95, length(UV - 0.5) * 1.4);
	COLOR = vec4(rgb * v, COLOR.a);
}
