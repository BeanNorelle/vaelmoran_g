shader_type particles;
render_mode disable_velocity, disable_force;

// Places every insect each frame from its index and the time, so the swarm is
// one controller's state rather than hundreds of simulated bodies. Each insect
// either rests on the guano pile or orbits the swarm centre; `airborne` decides
// how many have taken off, staggered so they lift a few at a time.
// All positions are in the emitter's local space (the emitter sits at the pile).

uniform vec3 center = vec3(0.0, 1.0, 0.0);
uniform vec3 pile_center = vec3(0.0);
uniform float pile_radius = 1.5;
uniform float pile_height = 0.6;
uniform float airborne = 0.1;
uniform float spread = 1.5;
uniform float erratic = 0.3;
uniform float speed = 1.0;
uniform float glow = 1.0;
uniform float seed = 0.0;
uniform float insect_scale = 0.12;

float h(float n) {
	return fract(sin(n * 12.9898 + seed * 78.233) * 43758.5453);
}

vec3 landed_at(float i) {
	float a = h(i) * 6.2831;
	float r = sqrt(h(i + 1.0)) * pile_radius;
	float rise = pile_height * (1.0 - (r * r) / (pile_radius * pile_radius));
	return pile_center + vec3(cos(a) * r, rise + 0.02, sin(a) * r);
}

vec3 flying_at(float t, float i) {
	float rr = spread * (0.3 + 0.7 * h(i + 2.0));
	float dir = h(i + 4.0) > 0.5 ? 1.0 : -1.0;
	float w = (0.7 + 1.3 * h(i + 3.0)) * speed * dir;
	float ph = h(i + 5.0) * 6.2831;
	float ang = t * w + ph;
	vec3 orbit = vec3(cos(ang) * rr,
		(h(i + 6.0) - 0.5) * spread * 0.7 + sin(t * (1.3 + h(i + 7.0)) + ph) * 0.22 * spread,
		sin(ang) * rr);
	vec3 jitter = erratic * 0.3 * vec3(sin(t * 7.1 + ph * 3.0), sin(t * 9.3 + ph * 5.0), sin(t * 8.2 + ph * 7.0));
	return center + orbit + jitter;
}

void start() {
	CUSTOM = vec4(0.0);
}

void process() {
	float i = float(INDEX);
	float t = TIME;
	// Staggered take-off: each insect has its own threshold on `airborne`.
	float fly = smoothstep(0.0, 1.0, clamp((airborne - h(i + 8.0) * 0.92) * 5.0, 0.0, 1.0));
	vec3 rest = landed_at(i);
	vec3 p = mix(rest, flying_at(t, i), fly);
	vec3 q = mix(rest, flying_at(t + 0.04, i), fly);
	vec3 fwd = q - p;
	fwd.y *= 0.35;
	if (fly < 0.05 || length(fwd) < 1e-4) {
		float a = h(i + 9.0) * 6.2831;
		fwd = vec3(cos(a), 0.0, sin(a));
	}
	fwd = normalize(fwd);
	vec3 right = normalize(cross(vec3(0.0, 1.0, 0.0), fwd));
	vec3 up = cross(fwd, right);
	float s = insect_scale * (0.8 + 0.4 * h(i + 10.0));
	TRANSFORM = mat4(vec4(right * s, 0.0), vec4(up * s, 0.0), vec4(fwd * s, 0.0), vec4(p, 1.0));
	CUSTOM = vec4(h(i + 11.0), fly, glow, 0.0);
	ACTIVE = true;
}
