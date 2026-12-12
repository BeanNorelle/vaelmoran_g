shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D albedo_texture : source_color, hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D metallic_texture : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D roughness_texture : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap, repeat_enable;
uniform vec4 albedo_color : source_color = vec4(1.0);
uniform float metallic = 1.0;
uniform float roughness = 1.0;
uniform float specular = 0.5;
uniform float normal_scale = 1.0;
uniform vec3 uv_scale = vec3(1.0);
uniform vec3 uv_offset = vec3(0.0);
uniform vec2 cutaway_feet;
uniform vec2 cutaway_head;
uniform float cutaway_radius = 1.0;
uniform float cutaway_softness = 0.45;
uniform float walker_depth;
uniform vec3 cutaway_camera_position;
uniform bool cutaway_enabled = false;

const float BAYER[16] = float[16](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);

void vertex() {
	UV = UV * uv_scale.xy + uv_offset.xy;
}

void fragment() {
	// Shadow passes keep the full prop silhouette, so the opening cannot brighten the cavern.
	bool main_view = distance(INV_VIEW_MATRIX[3].xyz, cutaway_camera_position) < 0.001;
	if (cutaway_enabled && main_view) {
		vec2 pixel = SCREEN_UV * VIEWPORT_SIZE;
		vec2 body = cutaway_head - cutaway_feet;
		float along = clamp(dot(pixel - cutaway_feet, body) / max(dot(body, body), 0.001), 0.0, 1.0);
		float radius = length(pixel - cutaway_feet - along * body) / cutaway_radius;
		float opening = 1.0 - smoothstep(1.0 - cutaway_softness, 1.0, radius);
		opening *= smoothstep(0.2, 0.5, walker_depth + VERTEX.z);
		ivec2 cell = ivec2(mod(FRAGCOORD.xy, 4.0));
		float threshold = (BAYER[cell.x + cell.y * 4] + 0.5) / 16.0;
		if (opening > threshold) {
			discard;
		}
	}
	ALBEDO = texture(albedo_texture, UV).rgb * albedo_color.rgb;
	METALLIC = texture(metallic_texture, UV).b * metallic;
	ROUGHNESS = texture(roughness_texture, UV).g * roughness;
	SPECULAR = specular;
	NORMAL_MAP = texture(normal_texture, UV).rgb;
	NORMAL_MAP_DEPTH = normal_scale;
}
