// Shared by swarm_insect.gdshader and its occluded silhouette pass so both
// fold and flap the wings identically. UV.x > 0.9 marks wing vertices;
// INSTANCE_CUSTOM.x is the insect's random phase, .y how much it is in flight.
vec3 swarm_wing_vertex(vec3 vertex, float part, float phase, float fly, float time) {
	if (part <= 0.9) {
		return vertex;
	}
	float side = sign(vertex.x);
	vec3 hinge = vec3(side * 0.08, 0.12, 0.2);
	vec3 v = vertex - hinge;
	// Flap about the body axis while flying.
	float flap = (sin(time * 52.0 + phase * 6.2831) * 0.9 + 0.2) * fly * side;
	v = vec3(v.x * cos(flap) - v.y * sin(flap), v.x * sin(flap) + v.y * cos(flap), v.z);
	// At rest the wings fold back along the abdomen.
	float fold = (1.0 - fly) * 1.15 * side;
	v = vec3(v.x * cos(fold) + v.z * sin(fold), v.y, -v.x * sin(fold) + v.z * cos(fold));
	return hinge + v;
}
