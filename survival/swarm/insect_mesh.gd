extends RefCounted
class_name VaelmoraInsectMesh

# Low-poly guano-swarm insect, built in code (~170 triangles). Body runs along
# +Z (head forward), one unit long; the particle shader scales it down.
# UV.x tags each part for the insect shader: 0 = chitin, 0.5 = glowing abdomen,
# 1 = wing. Wings are hinged at the thorax and animated in the vertex shader.

enum Kind { WORKER, CARRYING, GORGED }


static func build(variant: Kind) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var gorged := variant == Kind.GORGED
	# Head, thorax, abdomen. The gorged variant carries a swollen abdomen.
	_ellipsoid(st, Vector3(0, 0.04, 0.44), Vector3(0.11, 0.10, 0.10), 0.0)
	_ellipsoid(st, Vector3(0, 0.05, 0.22), Vector3(0.13, 0.12, 0.16), 0.0)
	var abdomen := Vector3(0.22, 0.20, 0.40) if gorged else Vector3(0.15, 0.13, 0.32)
	_ellipsoid(st, Vector3(0, 0.02 - (0.04 if gorged else 0.0), -0.2 - (0.06 if gorged else 0.0)), abdomen, 0.5)
	# Antennae and legs as thin blades: enough to break the silhouette up close.
	for side in [-1.0, 1.0]:
		_blade(st, Vector3(side * 0.04, 0.1, 0.52), Vector3(side * 0.22, 0.26, 0.78), 0.012)
		for k in 3:
			var z := 0.3 - k * 0.1
			_blade(st, Vector3(side * 0.1, 0.0, z), Vector3(side * 0.3, -0.16, z + 0.08 - k * 0.1), 0.014)
	# Forewings: long, narrow, translucent.
	for side in [-1.0, 1.0]:
		_wing(st, side)
	st.generate_normals()
	return st.commit()


static func _ellipsoid(st: SurfaceTool, c: Vector3, r: Vector3, part: float) -> void:
	var rings := 4
	var segs := 6
	var pts := []
	for i in rings + 1:
		var row := []
		var phi := PI * float(i) / rings
		for j in segs:
			var theta := TAU * float(j) / segs
			row.append(c + Vector3(sin(phi) * cos(theta) * r.x, cos(phi) * r.y, sin(phi) * sin(theta) * r.z))
		pts.append(row)
	for i in rings:
		for j in segs:
			var a: Vector3 = pts[i][j]
			var b: Vector3 = pts[i][(j + 1) % segs]
			var d: Vector3 = pts[i + 1][j]
			var e: Vector3 = pts[i + 1][(j + 1) % segs]
			_tri(st, a, d, b, part)
			_tri(st, b, d, e, part)


static func _blade(st: SurfaceTool, a: Vector3, b: Vector3, w: float) -> void:
	var up := Vector3(0, w, 0)
	_tri(st, a - up, b, a + up, 0.0)


static func _wing(st: SurfaceTool, side: float) -> void:
	var hinge := Vector3(side * 0.08, 0.12, 0.22)
	var lead := Vector3(side * 0.42, 0.14, 0.06)
	var tip := Vector3(side * 0.78, 0.12, -0.32)
	var trail := Vector3(side * 0.3, 0.12, -0.28)
	var root := Vector3(side * 0.06, 0.12, 0.02)
	_tri(st, hinge, lead, tip, 1.0)
	_tri(st, hinge, tip, trail, 1.0)
	_tri(st, hinge, trail, root, 1.0)


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, part: float) -> void:
	for v in [a, b, c]:
		st.set_uv(Vector2(part, 0))
		st.add_vertex(v)
