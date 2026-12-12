shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, fog_disabled;

uniform sampler2D pigment : source_color, filter_linear_mipmap;
uniform vec4 glow_color : source_color = vec4(1.0, 0.55, 0.16, 1.0);
uniform float glow_energy : hint_range(0.0, 3.0) = 1.0;
uniform float pulse = 1.0;
varying vec3 local_position;

void vertex() {
	local_position = VERTEX;
}

void fragment() {
	vec3 paint = texture(pigment, UV).rgb;
	float pale = smoothstep(0.07, 0.49, dot(paint, vec3(0.21, 0.72, 0.07)));
	// The hanging bulb is offset from the shaft, below the angled crossbar.
	float bulb = smoothstep(0.085, 0.14, local_position.x)
		* smoothstep(0.52, 0.60, local_position.y)
		* (1.0 - smoothstep(0.76, 0.82, local_position.y));
	ALBEDO = glow_color.rgb * glow_energy * pulse;
	ALPHA = bulb * (0.14 + 0.54 * pale);
}
