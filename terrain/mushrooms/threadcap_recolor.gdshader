shader_type spatial;
// Threadcap stages 1-2 were painted grey-pink with lilac caps, the mature
// stage 3 a warm pale straw. This keeps each texture's own light and shade
// (its luminance) and repaints it in stage 3's palette, which runs from a
// saturated olive-brown in the shadows to a soft cream in the highlights.

uniform sampler2D base_color : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D roughness_metallic : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
// Stage 3's colour divided by its luminance, measured from its texture.
uniform vec3 shadow_ratio = vec3(1.1, 1.0, 0.72);
uniform vec3 light_ratio = vec3(1.03, 1.0, 0.9);
uniform float brightness = 1.3;

vec3 to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

void fragment() {
	// Sampled without source_color, so these are the painted sRGB values.
	vec3 painted = texture(base_color, UV).rgb;
	float luma = dot(painted, vec3(0.2126, 0.7152, 0.0722)) * brightness;
	vec3 ratio = mix(shadow_ratio, light_ratio, smoothstep(0.1, 0.75, luma));
	ALBEDO = to_linear(clamp(luma * ratio, 0.0, 1.0));
	vec4 rm = texture(roughness_metallic, UV);
	ROUGHNESS = rm.g;
	METALLIC = rm.b;
	NORMAL_MAP = texture(normal_map, UV).rgb;
}
