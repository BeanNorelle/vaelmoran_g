shader_type spatial;

uniform sampler2D slate : source_color, filter_linear_mipmap;
uniform sampler2D surface_map : filter_linear_mipmap;
uniform sampler2D normals : hint_normal, filter_linear_mipmap;
uniform vec4 tip_color : source_color = vec4(0.10, 0.91, 0.90, 1.0);
uniform vec4 thread_color : source_color = vec4(0.48, 0.82, 1.0, 1.0);
uniform vec4 ridge_color : source_color = vec4(0.82, 0.78, 0.99, 1.0);
uniform float glow_strength : hint_range(0.0, 2.0) = 0.39;
varying float local_height;

void vertex() {
	local_height = VERTEX.y;
}

void fragment() {
	vec3 base = texture(slate, UV).rgb;
	vec3 surface = texture(surface_map, UV).rgb;
	ALBEDO = base;
	ROUGHNESS = surface.g;
	METALLIC = surface.b;
	NORMAL_MAP = texture(normals, UV).rgb;
	// Cyan growth has much stronger green and blue channels than the slate.
	float cyan = min(base.g, base.b) - base.r;
	float growth = smoothstep(0.045, 0.23, cyan) * smoothstep(0.10, 0.43, base.g);
	// Follow the baked strand hues so adjacent branches can differ at the same elevation.
	float blue_bias = (base.b - base.g) / max(base.b, 0.001);
	float ridge = smoothstep(0.20, 0.42, local_height);
	float lavender = ridge * smoothstep(0.04, 0.37, blue_bias);
	vec3 glow = mix(tip_color.rgb, thread_color.rgb, ridge * 0.68);
	glow = mix(glow, ridge_color.rgb, lavender);
	float core = smoothstep(0.20, 0.90, max(base.g, base.b));
	EMISSION = glow * glow_strength * growth * mix(0.44, 1.22, core);
}
