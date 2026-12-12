shader_type spatial;
render_mode cull_disabled;

uniform sampler2D pigment : source_color, filter_linear_mipmap;

void fragment() {
	vec3 cloth = texture(pigment, UV).rgb;
	// The scan is single-sided, so with culling off the inside of the cloak is
	// drawn as well, and that surface faces the fire. Keep it in shadow so the
	// silhouette reads as cloth and the lit side stays a gradient.
	if (!FRONT_FACING) {
		ALBEDO = cloth * 0.1;
		ROUGHNESS = 0.9;
		SPECULAR = 0.0;
		EMISSION = vec3(0.0);
	} else {
		ALBEDO = cloth;
		ROUGHNESS = 0.56;
		SPECULAR = 0.36;
		float rim = pow(1.0 - clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0), 1.65);
		// A little texture in the unlit side keeps the face and clothing distinct.
		EMISSION = cloth * 0.065 + vec3(0.009, 0.014, 0.019) + vec3(0.055, 0.09, 0.12) * rim;
	}
}
