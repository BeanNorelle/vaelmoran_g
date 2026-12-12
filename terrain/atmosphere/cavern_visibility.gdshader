shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled, depth_draw_never, depth_test_disabled, shadows_disabled;

uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform vec3 player_position;
uniform vec4 basalt : source_color = vec4(0.12549, 0.15686, 0.18824, 1.0);
uniform vec4 abyss : source_color = vec4(0.06275, 0.07843, 0.09804, 1.0);
uniform float clear_radius = 5.0;
uniform vec4 visibility_distances = vec4(10.0, 15.0, 20.0, 30.0);
uniform float maximum_distance = 40.0;
uniform float lantern_scale = 1.0;
uniform float density = 1.0;
uniform float falloff = 1.0;
uniform float height_fog = 0.12;
uniform vec4 visibility_stops = vec4(0.85, 0.60, 0.35, 0.10);
uniform float lip_height = 9.85;
uniform float lip_thickness = 0.75;
uniform float lip_rim = 0.55;
uniform float lip_mist = 0.45;
uniform vec4 lip_tint : source_color = vec4(0.3, 0.63, 0.72, 1.0);
uniform vec4 lamp_positions[32];
uniform vec4 lamp_hues[32];
// Lamps held to the ground they stand over, marked per light with a fog_ground
// meta. Their spill stops at rock that rises out of the pool.
uniform float lamp_ground[32];
uniform float lamp_lift = 0.0;
uniform float lamp_spill = 0.0;
// Centre and radius of the hut's shell, the one form in the basin that encloses
// a lamp. Inside it the lamp spill is held to the ground.
uniform vec4 shell_mask = vec4(41.0, 11.9, -41.9, 2.9);

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

float interpolate_band(float start, float end, float t) {
	t = clamp(t, 0.0, 1.0);
	return mix(start, end, mix(t, smoothstep(0.0, 1.0, t), 0.35));
}

float visibility(float distance_xz) {
	if (distance_xz <= clear_radius) return 1.0;
	float start_distance = clear_radius;
	float start_visibility = 1.0;
	for (int i = 0; i < 4; i++) {
		float end_distance = visibility_distances[i];
		float end_visibility = visibility_stops[i];
		if (distance_xz <= end_distance) {
			float t = smoothstep(start_distance, end_distance, distance_xz);
			return mix(start_visibility, end_visibility, t);
		}
		start_distance = end_distance;
		start_visibility = end_visibility;
	}
	float final_distance = max(maximum_distance, visibility_distances.w + 0.1);
	float final_t = smoothstep(visibility_distances.w, final_distance, distance_xz);
	return mix(start_visibility, 0.0, final_t);
}

vec3 world_at(vec2 uv, float sample_depth, mat4 inv_projection, mat4 inv_view) {
	vec3 ndc = vec3(uv * 2.0 - 1.0, mix(CLIP_SPACE_FAR, 1.0, sample_depth));
	vec4 view = inv_projection * vec4(ndc, 1.0);
	return (inv_view * vec4(view.xyz / view.w, 1.0)).xyz;
}

void fragment() {
	float depth = textureLod(scene_depth, SCREEN_UV, 0.0).r;
	vec2 pixel = 3.0 / VIEWPORT_SIZE;
	vec3 world = world_at(SCREEN_UV, depth, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX);
	float radius = length(world.xz - player_position.xz);
	float v = visibility(radius / max(0.1, lantern_scale));
	float basin = smoothstep(0.5, 5.0, player_position.y - world.y);
	v = pow(v, density * falloff * (1.0 + height_fog * basin));

	// Symmetric depth pairs cancel planar slopes. Nearby depth curvature
	// adds contact shading without a full-resolution normal buffer.
	vec2 span = vec2(dFdx(depth), dFdy(depth));
	float curvature = 0.0;
	float ahead_x = depth;
	float ahead_y = depth;
	for (int i = 0; i < 2; i++) {
		vec2 offset = i == 0 ? vec2(pixel.x, 0.0) : vec2(0.0, pixel.y);
		float ahead = textureLod(scene_depth, SCREEN_UV + offset, 0.0).r;
		float a = ahead - depth;
		float b = textureLod(scene_depth, SCREEN_UV - offset, 0.0).r - depth;
		float scale = max(0.00001, abs(span[i]) * 3.0);
		curvature += smoothstep(scale * 0.15, scale * 2.0, a + b)
			* (1.0 - smoothstep(0.0004, 0.0018, max(abs(a), abs(b))));
		if (i == 0) {
			ahead_x = ahead;
		} else {
			ahead_y = ahead;
		}
	}
	float contact = min(0.15, curvature * 0.075);
	// The spill stands in for light the scene's own geometry would otherwise
	// shadow, so it belongs on ground and on nothing that stands up off it.
	// Painted over a form it flattens it: the hut's shell lost its plates, its
	// teal gradient and its dark underside and read as a paper lantern. Rebuild
	// the facing from the depth taps the contact term already takes.
	vec3 along_x = world_at(SCREEN_UV + vec2(pixel.x, 0.0), ahead_x, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX) - world;
	vec3 along_y = world_at(SCREEN_UV + vec2(0.0, pixel.y), ahead_y, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX) - world;
	float facing_up = abs(normalize(cross(along_x, along_y)).y);
	float clearing = 1.0 - smoothstep(9.0, 24.0, length(world.xz - vec2(0.0, -28.0)));
	float low = (1.0 - smoothstep(7.2, 11.2, world.y)) * clearing;
	float wisps = 0.5 + 0.25 * sin(world.x * 0.54 + world.z * 0.23 + TIME * 0.095)
		+ 0.25 * sin(world.z * 0.87 - world.x * 0.29 - TIME * 0.14);
	float fog = 1.0 - v * (1.0 - low * wisps * 0.30);
	// A lamp's own light does reach the ground, but this pass then replaced most
	// of it with the abyss tint, so every pool read as a dark disc. Open the fog
	// to each lamp's reach and carry its hue through: warm lamps spill warm,
	// cool lamps spill cool, and neither depends on the player's lantern fuel.
	float lamp_open = 0.0;
	vec3 ground_tint = vec3(0.0);
	// The hut's shell encloses the fire, so the spill has to stop at it: painted
	// over the carapace it erased the plates, the teal gradient and the dark
	// underside and the dome read as a paper lantern. Everywhere else the spill
	// is left alone - the cliffs and the mushrooms need theirs.
	float in_shell = 1.0 - smoothstep(shell_mask.w * 0.75, shell_mask.w, distance(world, shell_mask.xyz));
	for (int i = 0; i < 32; i++) {
		float reach = lamp_positions[i].w;
		if (reach <= 0.0) {
			continue;
		}
		float glow = 1.0 - smoothstep(reach * 0.2, reach, distance(world, lamp_positions[i].xyz));
		glow *= glow * lamp_hues[i].a;
		// Inside the shell a lamp only reaches the ground it stands over, never
		// whatever rises above it: the fire sits low in the doorway, so the
		// carapace above and behind it falls away into the cool tones.
		float rise = max(world.y - lamp_positions[i].y, 0.0);
		float grounded = smoothstep(0.55, 0.85, facing_up) * (1.0 - smoothstep(0.25, 1.1, rise));
		// A lamp flagged fog_ground is held to the flat of the terrain instead:
		// its wash stops where rock turns up away from the pool, but the caps
		// standing in that pool keep the lift they are lit to be the source.
		float hug = smoothstep(0.55, 0.85, facing_up);
		float hold = mix(mix(1.0, grounded, in_shell), hug, lamp_ground[i]);
		float lit = glow * hold;
		lamp_open = max(lamp_open, lit);
		ground_tint += lamp_hues[i].rgb * lit;
	}
	fog = clamp(fog - lamp_open * lamp_lift, 0.0, 1.0);
	// The near lip of the basin sits past the lantern's reach, so the drop used
	// to end the frame as a dead black edge. Trace its silhouette with a thin
	// sheen and let a slow veil climb off it, both keyed to the plateau height.
	float lip_band = exp(-pow((world.y - lip_height) / lip_thickness, 2.0));
	float lip_break = smoothstep(0.0004, 0.0024, length(span));
	float sheen = lip_band * (0.22 + 0.78 * lip_break);
	float rise = world.y + TIME * 0.24;
	float veil = lip_band * (0.5 + 0.5 * sin(world.x * 0.41 - rise * 0.85))
		* (0.5 + 0.5 * sin(world.z * 0.33 + rise * 0.55)) * lip_mist;
	fog = clamp(fog - sheen * lip_rim * 0.5 - veil * 0.22, 0.0, 1.0);
	vec3 tint = mix(basalt.rgb, abyss.rgb, smoothstep(0.42, 1.0, fog));
	tint = mix(tint, vec3(0.038, 0.068, 0.116), low * 0.58);
	tint = mix(tint, lip_tint.rgb * 0.55, veil * 0.7);
	// Fade both the visible scene and the fog tint as the lantern dies.
	float brightness = 0.25 + 0.25 * smoothstep(0.125, 0.25, lantern_scale)
		+ 0.5 * smoothstep(0.25, 1.0, lantern_scale);
	ALPHA = 1.0 - brightness * (1.0 - fog) * (1.0 - contact);
	// A faint cool fill preserves the shape of nearby ground in unlit pockets.
	float near_ground = (1.0 - smoothstep(1.5, 5.0, radius)) * v;
	float dark_adaptation = 1.0 - smoothstep(0.45, 0.65, lantern_scale);
	vec3 nearby_fill = vec3(0.024, 0.039, 0.049) * near_ground * dark_adaptation;
	// The sheen stays lit on empty fuel so the threshold keeps reading.
	nearby_fill += lip_tint.rgb * (sheen * lip_rim * 0.42 + veil * 0.2);
	// A shallow bank follows the near approach and blends the lower cliff into the void.
	float camp = 1.0 - smoothstep(7.0, 17.0, distance(player_position.xz, vec2(40.0, -39.0)));
	float bank = smoothstep(0.05, 0.32, -world.y + player_position.y);
	// Three tempos at different scales. One static ramp across the bottom of
	// the frame reads as a gradient overlay rather than as weather.
	float roll_a = sin(world.x * 0.43 + world.z * 0.29 + TIME * 0.10);
	float roll_b = sin(world.z * 0.73 - world.x * 0.19 - TIME * 0.16);
	float roll_c = sin(world.x * 0.11 - world.z * 0.37 + TIME * 0.042);
	float layers = 0.62 + 0.24 * roll_a + 0.14 * roll_b * roll_c;
	float mist = camp * smoothstep(0.30, 0.94, SCREEN_UV.y) * (0.15 + bank * 0.33) * layers;
	vec3 scattering = vec3(0.058, 0.108, 0.166) * mist;
	ALPHA = ALPHA + (1.0 - ALPHA) * mist;
	// Capped so a cluster of lamps lifts the murk without bleaching it out.
	vec3 lit_spill = min(ground_tint * lamp_spill, vec3(0.42));
	// Inside a lamp's reach the cool terms have to step back, or the mist and the
	// near-ground fill both add on top of the amber and the mix lands on a muddy
	// pink. The lamp's own hue is the only thing that should survive there.
	float cool_hold = 1.0 - lamp_open * 0.78;
	vec3 fog_light = scattering * cool_hold + brightness * tint * fog
		+ nearby_fill * cool_hold + lit_spill;
	// The terrain mesh stops short of the lower-left and the seam read as a
	// cut-out. A corner veil keyed to screen space dissolves the edge without
	// reaching the rest of the foreground.
	float corner = 1.0 - smoothstep(0.02, 0.66, SCREEN_UV.x + SCREEN_UV.y);
	// Let the foreground bank cover both sides of the exposed mesh seam.
	float bank_edge = SCREEN_UV.y - 0.83 - SCREEN_UV.x * 0.52
		+ 0.07 * (0.5 * roll_a + 0.3 * roll_b + 0.2 * roll_c)
		+ 0.05 * sin(SCREEN_UV.x * 9.4 + TIME * 0.13);
	float bank_cover = camp * clamp(smoothstep(-0.20, 0.16, bank_edge) * 0.82
		+ corner * (0.70 + 0.30 * roll_b), 0.0, 1.0);
	// A single flat fill is what made the bank look like a pasted polygon, so
	// the tone rides the same three tempos as the mist above it.
	vec3 bank_tone = vec3(0.046, 0.086, 0.138) * (0.7 + 0.52 * layers);
	fog_light = mix(fog_light, bank_tone, bank_cover);
	ALPHA = mix(ALPHA, 1.0, bank_cover * 0.92);
	// The blend is ALPHA * ALBEDO + (1 - ALPHA) * scene, so dividing by ALPHA makes
	// the overlay add a constant whatever its coverage - but the framebuffer
	// clamps ALBEDO to 1, so wherever ALPHA was small the lamp spill overflowed
	// and was thrown away. Contact shading was the only thing lifting ALPHA back
	// into range, which is why every depth edge came back as a bright fringe in
	// the nearest lamp's hue: orange down the walker, teal round the mushroom
	// caps. Holding ALPHA at the brightest channel keeps the divide in range.
	ALPHA = max(ALPHA, max(fog_light.r, max(fog_light.g, fog_light.b)));
	ALBEDO = fog_light / ALPHA;
}
