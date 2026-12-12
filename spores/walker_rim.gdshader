shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, depth_test_disabled, cull_back, shadows_disabled;

// Overlay on every walker mesh. Two jobs, decided per pixel from the scene's
// depth:
//  - visible: a thin pale rim so she separates from dark ground and the swarm.
//  - hidden behind a prop: an occluded silhouette (outline plus a faint teal
//    fill) drawn over the prop, so the prop stays whole and she stays findable.
// It draws with the depth test off and compares against the depth texture
// itself, so it needs no list of occluders: every opaque object counts.

uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform vec3 rim_color : source_color = vec3(0.82, 0.85, 0.81);
uniform float rim_strength = 0.55;
uniform float rim_power = 3.0;
uniform vec3 outline_color : source_color = vec3(0.82, 0.85, 0.81);
uniform vec3 fill_color : source_color = vec3(0.5, 0.78, 0.79);
uniform float fill_alpha = 0.16;
uniform float outline_alpha = 0.85;
uniform float outline_power = 2.2;
// Metres something must stand in front of her before it counts as hiding her.
// Larger than her body is thick, so her own arms never trigger it, and than
// the spore powder her feet sink into, so that never ghosts her feet.
uniform float occlusion_bias = 0.6;
// Over this many metres past the bias the silhouette fades in, so ground
// cover just in front of her blends out instead of popping.
uniform float occlusion_fade = 0.6;

varying float up;

void vertex() {
	up = clamp((MODEL_NORMAL_MATRIX * NORMAL).y * 0.5 + 0.6, 0.0, 1.0);
}

void fragment() {
	float depth = textureLod(scene_depth, SCREEN_UV, 0.0).r;
	// CLIP_SPACE_FAR maps the sample into this renderer's NDC depth range.
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, mix(CLIP_SPACE_FAR, 1.0, depth));
	vec4 view = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	float scene_z = view.z / view.w;
	// View space looks down -Z: more negative is farther from the camera.
	float gap = scene_z - VERTEX.z;
	bool hidden = gap > 0.12;
	float shown = smoothstep(occlusion_bias, occlusion_bias + occlusion_fade, gap);

	float facing = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	if (hidden) {
		float edge = pow(1.0 - facing, outline_power);
		ALBEDO = mix(fill_color, outline_color, edge);
		// Barely covered (powder, low clutter): nothing; well behind a prop: full.
		ALPHA = mix(fill_alpha, outline_alpha, edge) * shown;
	} else {
		float rim = pow(1.0 - facing, rim_power) * rim_strength * mix(0.55, 1.0, up);
		ALBEDO = rim_color;
		ALPHA = rim;
	}
}
