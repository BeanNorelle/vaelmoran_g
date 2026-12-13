extends RefCounted

# Generates the Mycelial Shelf's fallen fungal stalk: a long, slightly bowed,
# tapering tube with a torn root flare at the base, fibrous streaks and ragged
# end caps. Local +X runs from the base (x = 0) to the broken top (x = length).
# Used by tools/level/build_mycelial_shelf.gd, which saves the result to
# fallen_stalk_mesh.res, so nothing is generated when the game runs.

const RINGS := 44
const SIDES := 26


static func make_mesh(length: float, base_radius: float, top_radius: float, bow: float, growth_seed: int) -> ArrayMesh:
	var lumps := FastNoiseLite.new()
	lumps.seed = growth_seed
	lumps.frequency = 0.35
	var fibre := FastNoiseLite.new()
	fibre.seed = growth_seed + 1
	fibre.frequency = 0.9
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings: Array = []
	for i in RINGS + 1:
		var t := float(i) / RINGS
		var centre := _centre(t, length, bow)
		var flare := 1.0 + 0.75 * pow(1.0 - smoothstep(0.0, 0.12, t), 2.0)
		var radius := lerpf(base_radius, top_radius, pow(t, 0.8)) * flare
		var ring: Array = []
		for j in SIDES:
			var a := TAU * j / SIDES
			var bump := lumps.get_noise_2d(t * length, a * 2.0) * 0.12 + fibre.get_noise_2d(a * 9.0, t * 3.0) * 0.035
			# The root end is torn: ragged ribs flare out unevenly.
			if t < 0.1:
				bump += maxf(0.0, fibre.get_noise_2d(a * 5.0, 7.0)) * 0.5 * (1.0 - t / 0.1)
			var r := radius * (1.0 + bump)
			var p := centre + Vector3(0, sin(a), cos(a)) * r
			# Pale stalk with darker fibrous streaks running its length.
			var streak := clampf(0.5 + fibre.get_noise_2d(a * 14.0, t * 0.6) * 2.2, 0.0, 1.0)
			var rot := clampf(lumps.get_noise_2d(t * length * 0.7, a * 1.3) * 2.0, 0.0, 1.0)
			var col := Color(0.74, 0.74, 0.64).lerp(Color(0.40, 0.42, 0.37), streak * 0.75)
			# Patches where it has started to rot back into the shelf.
			col = col.lerp(Color(0.36, 0.29, 0.22), rot * 0.7)
			col = col.lerp(Color(0.45, 0.38, 0.30), (1.0 - smoothstep(0.0, 0.08, t)) * 0.6)
			ring.append([p, col, Vector2(float(j) / SIDES, t * length * 0.5)])
		rings.append(ring)
	for i in RINGS:
		for j in SIDES:
			var j2 := (j + 1) % SIDES
			_quad(st, rings[i][j], rings[i][j2], rings[i + 1][j2], rings[i + 1][j])
	# Ragged end caps showing the darker inner flesh.
	_end_cap(st, rings[0], _centre(0.0, length, bow) + Vector3(-0.15, 0, 0), true)
	_end_cap(st, rings[RINGS], _centre(1.0, length, bow) + Vector3(0.25, 0, 0), false)
	st.generate_normals()
	return st.commit()


static func _centre(t: float, length: float, bow: float) -> Vector3:
	return Vector3(t * length, 0.0, sin(t * PI) * bow)


static func _quad(st: SurfaceTool, a: Array, b: Array, c: Array, d: Array) -> void:
	for v: Array in [a, c, b, a, d, c]:
		st.set_color(v[1])
		st.set_uv(v[2])
		st.add_vertex(v[0])


static func _end_cap(st: SurfaceTool, ring: Array, tip: Vector3, flip: bool) -> void:
	var flesh := Color(0.42, 0.34, 0.26)
	for j in ring.size():
		var a: Array = ring[j]
		var b: Array = ring[(j + 1) % ring.size()]
		var order: Array = [a, b] if flip else [b, a]
		st.set_color(flesh)
		st.set_uv(Vector2.ZERO)
		st.add_vertex(tip)
		for v: Array in order:
			st.set_color(flesh.lerp(v[1], 0.3))
			st.set_uv(v[2])
			st.add_vertex(v[0])


## Capsule shapes covering the stalk, for a StaticBody3D: [shape, transform].
static func collision(length: float, base_radius: float, top_radius: float, bow: float, pieces := 4) -> Array:
	var out := []
	for k in pieces:
		var t0 := float(k) / pieces
		var t1 := float(k + 1) / pieces
		var a := _centre(t0, length, bow)
		var b := _centre(t1, length, bow)
		var r := lerpf(base_radius, top_radius, (t0 + t1) * 0.5) * (1.25 if k == 0 else 1.0)
		var shape := CapsuleShape3D.new()
		shape.radius = r
		shape.height = a.distance_to(b) + 2.0 * r
		var basis := Basis(Quaternion(Vector3.UP, (b - a).normalized()))
		out.append([shape, Transform3D(basis, (a + b) * 0.5)])
	return out
