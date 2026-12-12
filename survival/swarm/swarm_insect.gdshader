shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;

// Draws one guano-swarm insect per particle. INSTANCE_CUSTOM comes from
// swarm_particles.gdshader: x = random phase, y = in flight (0..1), z = glow.

uniform vec3 body_color : source_color = vec3(0.16, 0.15, 0.14);
uniform vec3 glow_color : source_color = vec3(1.0, 0.62, 0.24);
uniform float glow_energy = 3.0;
uniform vec3 wing_color : source_color = vec3(0.62, 0.64, 0.6);

varying float part;
varying float phase;
varying float glow;
varying float tail;

void vertex() {
	part = UV.x;
	phase = INSTANCE_CUSTOM.x;
	float fly = INSTANCE_CUSTOM.y;
	glow = INSTANCE_CUSTOM.z;
	tail = smoothstep(-0.3, -0.55, VERTEX.z);
	if (part > 0.9) {
		float side = sign(VERTEX.x);
		vec3 hinge = vec3(side * 0.08, 0.12, 0.2);
		vec3 v = VERTEX - hinge;
		// Flap about the body axis while flying.
		float flap = (sin(TIME * 52.0 + phase * 6.2831) * 0.9 + 0.2) * fly * side;
		v = vec3(v.x * cos(flap) - v.y * sin(flap), v.x * sin(flap) + v.y * cos(flap), v.z);
		// At rest the wings fold back along the abdomen.
		float fold = (1.0 - fly) * 1.15 * side;
		v = vec3(v.x * cos(fold) + v.z * sin(fold), v.y, -v.x * sin(fold) + v.z * cos(fold));
		VERTEX = hinge + v;
	}
}

void fragment() {
	ROUGHNESS = 0.6;
	// Read as dark chitin against lit ground, with a pale edge so the bodies
	// still separate from the dark. The amber is a speck at the abdomen tip,
	// not a coal: at play zoom a whole glowing abdomen reads as embers.
	float edge = pow(1.0 - clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0), 2.2);
	if (part > 0.9) {
		ALBEDO = wing_color * 0.45;
		ALPHA = 0.55;
		EMISSION = vec3(0.55, 0.6, 0.58) * edge * 0.25;
	} else {
		ALBEDO = body_color * 0.35;
		ALPHA = 1.0;
		EMISSION = vec3(0.6, 0.64, 0.6) * edge * 0.12;
		if (part > 0.25) {
			float pulse = 0.75 + 0.25 * sin(TIME * 3.0 + phase * 20.0);
			EMISSION += glow_color * glow_energy * glow * pulse * mix(0.0, 0.3, tail);
		}
	}
}
