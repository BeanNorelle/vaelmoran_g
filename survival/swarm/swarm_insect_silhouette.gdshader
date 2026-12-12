shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, depth_test_disabled, cull_disabled, shadows_disabled;

#include "res://survival/swarm/swarm_wings.gdshaderinc"

// Next pass on each swarm insect. Where a prop stands between the camera and
// the insect, it is drawn over the prop as a flat Muted Crimson mark, so a
// swarm round the far side of a puffball still reads as a threat. Where the
// insect is in plain view this pass draws nothing. Mirrors the walker's
// silhouette (spores/walker_rim.gdshader), in the danger colour.

uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform vec3 silhouette_color : source_color = vec3(0.65, 0.365, 0.384);
uniform float body_alpha = 0.75;
uniform float wing_alpha = 0.22;
// Insects are transparent, so only props are in the depth buffer: a small
// bias is enough to ignore ground they skim over.
uniform float occlusion_bias = 0.12;

varying float part;
varying float fly;

void vertex() {
	part = UV.x;
	fly = INSTANCE_CUSTOM.y;
	VERTEX = swarm_wing_vertex(VERTEX, part, INSTANCE_CUSTOM.x, INSTANCE_CUSTOM.y, TIME);
}

void fragment() {
	float depth = textureLod(scene_depth, SCREEN_UV, 0.0).r;
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, mix(CLIP_SPACE_FAR, 1.0, depth));
	vec4 view = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	// Resting insects sit half-buried in their pile: only fliers show through.
	if (fly < 0.35 || VERTEX.z >= view.z / view.w - occlusion_bias) {
		discard;
	}
	ALBEDO = silhouette_color;
	ALPHA = (part > 0.9 ? wing_alpha : body_alpha) * smoothstep(0.35, 0.7, fly);
}
